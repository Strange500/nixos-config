import os
import asyncio
from urllib.parse import urlparse, parse_qs
import hashlib
import base64
import re
from aiohttp.test_utils import TestClient, TestServer

os.environ.update(GRANTS_DB=':memory:', OWNER='alice', ORIGIN='https://test.invalid')
import server


async def test():
    async with TestClient(TestServer(server.app)) as c:
        assert (await c.get('/')).status == 403
        assert (await c.post('/mcp')).status == 401
        headers = {'Remote-User':'alice', 'Origin':server.BASE}
        assert (await c.get('/',headers=headers)).status == 200
        assert (await c.post('/api',headers={'Remote-User':'alice'})).status == 403
        assert (await c.post('/register',json={'redirect_uris':['https://evil.invalid']})).status == 400
        uri = 'https://chatgpt.com/connector_platform_oauth_redirect'
        chat = {'Origin':'https://chatgpt.com'}
        for origin in ('null', 'https://other.invalid'):
            assert (await c.post('/register',headers={'Origin':origin},json={'redirect_uris':[uri]})).status == 403
        assert (await c.post('/authorize',headers={**headers, **chat})).status == 403
        assert (await c.post('/mcp',headers=chat)).status == 401
        cid = (await (await c.post('/register',headers=chat,json={'redirect_uris':[uri]})).json())['client_id']
        verifier = 'x'*45
        challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).decode().rstrip('=')
        params = dict(client_id=cid, redirect_uri=uri, code_challenge=challenge, state='ok',
                      code_challenge_method='S256', response_type='code', resource=server.RESOURCE)
        assert not server.registered(uri,'0'*64)
        assert not server.registered('https://chatgpt.com/connector/oauth/other',cid)
        for v in ('wrong',verifier):
            page = await c.get('/authorize',params=params,headers=headers)
            assert page.headers['Referrer-Policy'] == 'strict-origin'
            assert "form-action 'self' https://chatgpt.com;" in page.headers['Content-Security-Policy']
            nonce = re.search('value="([^"]+)"',await page.text())[1]
            r = await c.post('/authorize',data={'nonce':nonce},headers=headers,allow_redirects=False)
            code = parse_qs(urlparse(r.headers['Location']).query)['code'][0]
            data = dict(code=code,code_verifier=v,grant_type='authorization_code',redirect_uri=uri,client_id=cid)
            r = await c.post('/token',data=data)
            assert r.status == (200 if v==verifier else 400)
            assert (await c.post('/token',data=data)).status == 400
        auth = {'Authorization':'Bearer '+(await r.json())['access_token']}
        async def rpc(method,params):
            return await (await c.post('/mcp',headers=auth,json=dict(id=1,method=method,params=params))).json()
        assert len((await rpc('tools/list',{}))['result']['tools']) == 2
        assert 'error' in await rpc('tools/call',{'name':'swipe'})


        assert 'error' in await rpc('tools/call',{'name':'refresh'})
        from tempfile import TemporaryDirectory
        with TemporaryDirectory() as tmp:
            server.refresh_path = server.Path(tmp)/'signal'
            payload = dict(name='refresh',args={})
            assert (await c.post('/api',json=payload)).status == 403
            assert not server.refresh_path.exists()
            assert (await c.post('/api',headers=headers,json=payload)).status == 202
            assert server.refresh_path.read_text() == 'refresh'
            assert not (await (await c.post('/api',headers=headers,json=payload)).json())['queued']


        with TemporaryDirectory() as tmp:
            path = tmp+'/grants.sqlite'
            import json
            grants = server.Grants(path)
            pair = json.loads(grants.exchange(cid).text)
            grants.db.close()
            assert pair['refresh_token'].encode() not in server.Path(path).read_bytes()
            grants = server.Grants(path)
            assert grants.get(pair['access_token'],'access') == (cid,)
            assert grants.exchange('wrong',pair['refresh_token']).status == 400
            assert grants.exchange(cid,pair['refresh_token']).status == 200
            assert grants.exchange(cid,pair['refresh_token']).status == 400
            grants.db.close()


asyncio.run(test())
