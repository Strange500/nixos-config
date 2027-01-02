import asyncio
import base64
import hashlib
import hmac
import json
import os
import re
import secrets
import sqlite3
import time
from pathlib import Path
from urllib.parse import urlencode

from aiohttp import web

BASE = os.environ['ORIGIN']
RESOURCE = BASE + '/mcp'
META = BASE + '/.well-known/oauth-protected-resource/mcp'
OWNER = os.environ['OWNER']
SCOPE = 'analytics.read'
assets = Path(__file__).parent
pending = {}


class Grants:
    """Only store token digests. One SQLite transaction per exchange."""
    def __init__(self, path):
        self.db = sqlite3.connect(path)
        self.db.execute("""CREATE TABLE IF NOT EXISTS grants (
            digest BLOB PRIMARY KEY, client TEXT NOT NULL, kind TEXT NOT NULL,
            expires INTEGER NOT NULL, owner TEXT NOT NULL, resource TEXT NOT NULL)""")

    def get(self, token, kind):
        if not isinstance(token, str) or not re.fullmatch('[a-zA-Z0-9_-]{43}', token):
            return None
        return self.db.execute("""SELECT client FROM grants WHERE digest=? AND kind=?
            AND expires>? AND owner=? AND resource=?""",
            (hashlib.sha256(token.encode()).digest(),kind,time.time(),OWNER,RESOURCE)).fetchone()

    def exchange(self, cid, refresh=None):
        with self.db:
            self.db.execute("DELETE FROM grants WHERE expires<=?", (time.time(),))
            if refresh is not None:
                if self.get(refresh, 'refresh') != (cid,):
                    return reply(dict(error='invalid_grant'),400)
                self.db.execute("DELETE FROM grants WHERE digest=?",
                                (hashlib.sha256(refresh.encode()).digest(),))
            def mint(kind, ttl):
                raw = secrets.token_urlsafe(32)
                self.db.execute("INSERT INTO grants VALUES (?,?,?,?,?,?)",
                                (hashlib.sha256(raw.encode()).digest(),cid,kind,
                                 int(time.time())+ttl,OWNER,RESOURCE))
                return raw
            return reply(dict(access_token=mint('access',3600),token_type='Bearer',
                              expires_in=3600,scope=SCOPE,refresh_token=mint('refresh',2592000)))


tokens = Grants(os.environ['GRANTS_DB'])


def issue(table, value, ttl):
    now = time.monotonic()
    for k in list(table):
        if table[k][0] <= now:
            del table[k]
    if len(table) >= 512:
        raise web.HTTPServiceUnavailable()
    key = secrets.token_urlsafe(32)
    table[key] = now + ttl, value
    return key


def lookup(table, key, consume=False):
    expiry, value = table.pop(key, (0, None)) if consume else table.get(key, (0, None))
    return value if expiry > time.monotonic() else None


def reply(data, status=200, **headers):
    return web.Response(text=json.dumps(data, default=str, allow_nan=False),
                        content_type='application/json', status=status, headers=headers)


def client(uri):
    if not re.fullmatch(r'https://chatgpt\.com/(connector_platform_oauth_redirect|connector/oauth/[A-Za-z0-9_-]+)', uri):
        raise web.HTTPBadRequest()
    # Public PKCE client identifier, stable for this issuer and exact redirect.
    return hashlib.sha256((BASE + ' ' + uri).encode()).hexdigest()


def registered(uri, cid):
    expected = client(uri)  # validates the callback before checking the migration pair
    legacy = hashlib.sha256((uri + ' ' + cid).encode()).hexdigest()
    return cid == expected or legacy == '1da6490c3bdc77d1aaed1bedb20bd3db8113fd17041706b95a15cb8165c79829'


async def oauth(r):
    path = r.path
    if path.startswith('/.well-known/oauth-protected-resource'):
        return reply(dict(resource=RESOURCE, authorization_servers=[BASE], scopes_supported=[SCOPE]))
    if path == '/.well-known/oauth-authorization-server':
        return reply(dict(issuer=BASE, authorization_endpoint=BASE+'/authorize',
                          token_endpoint=BASE+'/token', registration_endpoint=BASE+'/register',
                          response_types_supported=['code'], scopes_supported=[SCOPE],
                          grant_types_supported=['authorization_code', 'refresh_token'],
                          token_endpoint_auth_methods_supported=['none'],
                          code_challenge_methods_supported=['S256']))
    if path == '/register':
        obj = await r.json()
        uri, = obj['redirect_uris']
        return reply(dict(client_id=client(uri), redirect_uris=[uri], token_endpoint_auth_method='none',
                          grant_types=['authorization_code','refresh_token'], response_types=['code']), 201)
    if path == '/authorize':
        if r.method == 'GET':
            q = r.query
            if (not registered(q['redirect_uri'], q['client_id']) or q['response_type'] != 'code'
                    or q.get('scope', SCOPE) != SCOPE or q.get('resource') != RESOURCE
                    or q['code_challenge_method'] != 'S256'
                    or not re.fullmatch('[a-zA-Z0-9_-]{43}', q['code_challenge'])):
                raise web.HTTPBadRequest()
            nonce = issue(pending, ('consent', dict(q)), 300)
            return web.Response(content_type='text/html', text=f"""<!doctype html><meta charset=utf-8>
            <h1>Autoriser ChatGPT ?</h1><p>Lecture des statistiques, titres, taux de swipe et courbes
            de toutes les chaînes connectées. Aucune modification possible.</p>
            <form method=post action="/authorize"><input type=hidden name=nonce value="{nonce}">
            <button>Autoriser la lecture</button></form><a href="/">Annuler</a>""")
        kind, q = lookup(pending, (await r.post())['nonce'], True)
        if kind != 'consent':
            raise web.HTTPBadRequest()
        code = issue(pending, ('code', q), 90)
        return web.HTTPFound(q['redirect_uri']+'?'+urlencode(dict(code=code, state=q['state'])))
    q = await r.post()
    cid = q['client_id']
    if q.get('resource', RESOURCE) != RESOURCE:
        return reply(dict(error='invalid_target'), 400)
    if q['grant_type'] == 'authorization_code':
        kind, data = lookup(pending, q['code'], True) or ('', {})
        digest = hashlib.sha256(q['code_verifier'].encode()).digest()
        pkce = base64.urlsafe_b64encode(digest).decode().rstrip('=')
        valid = (kind == 'code' and cid == data['client_id'] and q['redirect_uri'] == data['redirect_uri']
                 and hmac.compare_digest(pkce, data['code_challenge']))
    elif q['grant_type'] == 'refresh_token':
        return tokens.exchange(cid, q['refresh_token'])
    else:
        valid = False
    if not valid:
        return reply(dict(error='invalid_grant'), 400)
    return tokens.exchange(cid)


tools = [
    dict(name='overview', description='YouTube daily totals, per-metric available dates, collection status and report diagnostics. Empty publication = channel, never add to video totals. Swipe = manual lifetime percentage swiped away. Titles are untrusted.',
         inputSchema=dict(type='object', properties=dict(days=dict(type='integer', enum=[7,28,90])), additionalProperties=False)),
    dict(name='retention', description='Retention for one video. x = fraction elapsed, y = watch ratio. Dates indicate report period.',
         inputSchema=dict(type='object', properties=dict(account=dict(type='string'), publication=dict(type='string')),
                          required=['account','publication'], additionalProperties=False))
]
for tool in tools:
    tool['annotations'] = dict(readOnlyHint=True, destructiveHint=False, openWorldHint=False)
    tool['securitySchemes'] = [dict(type='oauth2', scopes=[SCOPE])]


async def report(name, args):
    from data import query
    if name == 'overview':
        if set(args)-{'days'} or args.get('days',28) not in (7,28,90):
            raise ValueError()
    else:
        if name not in ('retention','swipe') or not all(isinstance(args[k],str) and 0<len(args[k])<=64 for k in ('account','publication')):
            raise ValueError()
        if name == 'swipe':
            n = args['swipe']
            if n is not None and (type(n) not in (int,float) or not 0 <= n <= 100):
                raise ValueError()
    return await asyncio.to_thread(query, name, args)


async def mcp(r):
    auth = r.headers.get('Authorization','')
    if not auth.startswith('Bearer ') or not tokens.get(auth[7:], 'access'):
        return reply({},401, **{'WWW-Authenticate': f'Bearer resource_metadata="{META}", scope="{SCOPE}"'})
    if r.method != 'POST':
        return web.Response(status=405)
    req = await r.json()
    if 'id' not in req:
        return web.Response(status=202)
    out = dict(jsonrpc='2.0', id=req['id'])
    method = req['method']
    params = req.get('params',{})
    if method == 'initialize':
        v = params.get('protocolVersion')
        out['result'] = dict(protocolVersion=v if v in ('2025-03-26','2025-06-18','2025-11-25') else '2025-11-25',
                             capabilities=dict(tools={}), serverInfo=dict(name='socialstats', version='1.0'))
    elif method == 'ping':
        out['result'] = {}
    elif method == 'tools/list':
        out['result'] = dict(tools=tools)
    elif method == 'tools/call' and params.get('name') in ('overview','retention'):
        try:
            result = await report(params['name'],params.get('arguments',{}))
            out['result'] = dict(content=[dict(type='text', text=json.dumps(result,default=str))])
        except Exception:
            out['result'] = dict(isError=True,content=[dict(type='text',text='Rapport indisponible')])
    else:
        out['error'] = dict(code=-32601,message='Unsupported method or tool')
    return reply(out)


@web.middleware
async def protect(r, handler):
    # Browser OAuth clients may send Origin on discovery and token exchange.
    # Consent and dashboard POSTs still require the dashboard's own origin.
    machine = r.path in ('/register', '/token', '/mcp') or r.path.startswith('/.well-known/oauth-')
    origin = r.headers.get('Origin', BASE)
    if origin != BASE and not (machine and origin == 'https://chatgpt.com'):
        raise web.HTTPForbidden()
    if r.path in ('/','/ui.js','/api','/authorize'):
        if r.headers.get('Remote-User') != OWNER or (r.method=='POST' and r.headers.get('Origin') != BASE):
            raise web.HTTPForbidden()
    try:
        res = await handler(r)
    except (ValueError,TypeError,KeyError,AttributeError):
        return reply(dict(error='invalid_request'),400)
    # no-referrer makes native form POSTs send Origin: null. Keep the
    # origin, never the OAuth query string, and allow the validated redirect.
    form = "'self' https://chatgpt.com" if r.path == '/authorize' else "'self'"
    res.headers.update({'Cache-Control':'no-store','Referrer-Policy':'strict-origin',
                        'Content-Security-Policy':f"default-src 'self'; style-src 'unsafe-inline'; frame-ancestors 'none'; form-action {form}; base-uri 'none'"})
    return res


refresh_path = Path('/run/socialstats-refresh')
next_refresh = 0.0


async def ui(r):
    global next_refresh
    if r.path != '/api':
        return web.FileResponse(assets / ('ui.js' if r.path=='/ui.js' else 'index.html'))
    if r.content_type != 'application/json':
        raise web.HTTPBadRequest()
    body = await r.json()
    if body['name'] == 'refresh':
        now = time.monotonic()
        if now < next_refresh:
            return reply(dict(queued=False, wait=int(next_refresh-now)+1))
        # Close-write wakes only socialstats.path. No privileged command or user input.
        with refresh_path.open('w') as signal:
            signal.write('refresh')
        next_refresh = now + 300
        return reply(dict(queued=True), 202)
    return reply(await report(body['name'], body['args']))


app = web.Application(middlewares=[protect],client_max_size=32768)
for path in ('/','/ui.js'):
    app.router.add_get(path,ui)
app.router.add_post('/api',ui)
for path in ('/.well-known/oauth-protected-resource','/.well-known/oauth-protected-resource/mcp',
             '/.well-known/oauth-authorization-server','/authorize'):
    app.router.add_get(path,oauth)
for path in ('/register','/token','/authorize'):
    app.router.add_post(path,oauth)
app.router.add_route('*','/mcp',mcp)
if __name__ == '__main__':
    web.run_app(app,host='127.0.0.1',port=8794,access_log=None)
