const $=id=>document.getElementById(id)
const palette=['#87e2c1','#bca2ff','#ffbf80','#92cafa']
const fmt=n=>n==null?'—':Number(n).toLocaleString('fr',{maximumFractionDigits:2})
function add(parent,tag,text){
  const el=document.createElement(tag)
  el.textContent=text
  parent.append(el)
  return el
}
async function api(name,args){
  $('error').textContent=''
  const res=await fetch('/api',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({name,args})})
  if(!res.ok||!res.headers.get('Content-Type')?.includes('json'))throw Error()
  return res.json()
}
window.onunhandledrejection=()=>{$('error').textContent='Rapport indisponible. Vérifier la session et la collecte socialstats.'}
let rows=[],channels=[],selected,version=0
function plot(id,sets,first,last,suffix){
  const c=$(id)
  c.hidden=!sets.some(s=>s.some(p=>p[1]!=null))
  if(c.hidden)return
  const w=c.clientWidth,h=230,d=devicePixelRatio
  c.width=w*d;c.height=h*d
  const ctx=c.getContext('2d')
  ctx.scale(d,d)
  const max=Math.max(suffix?100:1,...sets.flat().map(p=>p[1]))
  for(let i=0;i<5;i++){
    const y=14+i*46
    ctx.fillStyle='#303845';ctx.fillRect(60,y,w-70,1)
    ctx.fillStyle='#abb6ca';ctx.fillText(fmt(max*(4-i)/4)+suffix,0,y+3)
  }
  ctx.fillText(first,60,220);ctx.fillText(last,w-ctx.measureText(last).width-10,220)
  sets.forEach((s,i)=>{
    ctx.strokeStyle=ctx.fillStyle=palette[i%4];ctx.lineWidth=2
    let prev=null
    for(const [x,v] of s){
      if(v==null){prev=null;continue}
      const pt=[60+x*(w-72),198-v*184/max]
      if(prev){ctx.beginPath();ctx.moveTo(...prev);ctx.lineTo(...pt);ctx.stroke()}
      ctx.beginPath();ctx.arc(...pt,2,0,Math.PI*2);ctx.fill()
      prev=pt
    }
  })
}
const labels={views:'Vues',engagedViews:'Vues engagées',estimatedMinutesWatched:'Minutes',averageViewDuration:'Durée moyenne',averageViewPercentage:'Part visionnée',likes:'J’aime',comments:'Commentaires',shares:'Partages',subscribersGained:'Abonnés gagnés',subscribersLost:'Abonnés perdus'}
function availability(parent,x,reports=[]){
  const block=add(parent,'details','')
  add(block,'summary','Disponibilité par métrique')
  for(const [key,label] of Object.entries(labels)){
    add(block,'p',label+' · '+(x.available?.[key]||'—'))
  }
  for(const r of reports){
    const status=r.status==='ok'?r.row_count+' lignes':r.status==='empty'?'réponse vide':'erreur '+r.status
    add(block,'small',r.report.split(',').map(k=>labels[k]||k).join(', ')+' · '+status+' · '+r.checked.slice(0,16))
    add(block,'br','')
  }
}
let timer
$('reload').onclick=()=>load()
$('refresh').onclick=async()=>{
  const btn=$('refresh')
  btn.disabled=true
  try{
    const r=await api('refresh',{})
    $('feedback').textContent=r.queued?'Demande envoyée. Suivi automatique pendant cinq minutes.':'Demande récente. Réessayer dans '+r.wait+' s.'
    if(!r.queued)return
    clearInterval(timer)
    let left=30
    const previous=$('run').textContent
    timer=setInterval(async()=>{
      if(--left<=0){
        clearInterval(timer)
        $('feedback').textContent='Suivi terminé. Vérifier la dernière collecte.'
      }
      const run=await load()
      if(run?.finished&&$('run').textContent!==previous){
        clearInterval(timer)
        $('feedback').textContent='Collecte terminée. Rapports relus.'
      }
    },10000)
  }finally{btn.disabled=false}
}
async function load(){
  const rev=++version,days=+$('days').value
  const r=await api('overview',{days})
  if(rev!==version)return
  const run=r.collection
  const states={running:'en cours',ok:'terminée',partial:'partielle',error:'échec'}
  $('run').textContent=run?'Collecte '+states[run.status]+' · '+(run.finished||run.started).slice(0,19):'En attente de collecte'
  rows=r.rows
  channels=rows.filter(x=>!x.publication).sort((a,b)=>a.account.localeCompare(b.account))
  $('status').textContent=channels.length?r.start+' → '+r.end+' · Rapports quotidiens · Les totaux peuvent être partiels.':'Aucune chaîne vérifiée. Configurer les accès YouTube puis lancer socialstats.'
  $('cards').replaceChildren()
  const old=$('filter').value
  $('filter').replaceChildren(new Option('Toutes les chaînes',''))
  const series=channels.map((x,i)=>{
    $('filter').add(new Option(x.title||x.account,x.account))
    const card=add($('cards'),'article','')
    card.style.setProperty('--ink',palette[i%4])
    add(card,'strong',x.title||x.account)
    add(card,'b',fmt(x.views)+' vues')
    add(card,'div',fmt(x.minutes==null?null:x.minutes/60)+' h · '+fmt(x.subscribers)+' abonnés')
    add(card,'p','Gagnés +'+fmt(x.gained)+' / perdus −'+fmt(x.lost))
    add(card,'small',(x.days||0)+'/'+days+' jours · dernières vues '+(x.through||'—'))
    availability(card,x,(r.diagnostics||[]).filter(d=>d.account===x.account))
    const values=Array.from({length:days},(_,j)=>[j/(days-1),null])
    for(const t of r.trend)if(t.account===x.account)values[(Date.parse(t.day)-Date.parse(r.start))/86400000][1]=t.views
    return values
  })
  if(channels.some(x=>x.account===old))$('filter').value=old
  plot('trend',series,r.start,r.end,'')
  table()
  return run
}
function table(){
  $('list').replaceChildren()
  for(const x of rows){
    if(!x.publication||($('filter').value&&x.account!==$('filter').value)||!(x.title||x.publication).toLowerCase().includes($('search').value.toLowerCase()))continue
    const tr=add($('list'),'tr',''),td=add(tr,'td','')
    add(td,'button',x.title||x.publication).onclick=()=>detail(x)
    add(td,'br','')
    add(td,'small',(channels.find(a=>a.account===x.account)?.title||x.account)+' · '+x.published)
    for(const v of [x.views,x.engaged,x.minutes==null?null:x.minutes/60,x.gained,x.likes,x.comments,x.shares])add(tr,'td',fmt(v))
    add(tr,'td',x.swipe==null?'—':fmt(x.swipe)+' %')
  }
}
async function detail(x){
  const key=selected={account:x.account,publication:x.publication}
  $('availability').replaceChildren()
  availability($('availability'),x)
  $('title').textContent=x.title||x.publication
  $('swipe').value=x.swipe??''
  $('saved').textContent=x.updated_at?'Saisi le '+x.updated_at.slice(0,10):''
  $('detail').hidden=false;$('curve').hidden=true
  $('period').textContent='Chargement…'
  $('detail').scrollIntoView()
  const data=await api('retention',key)
  if(selected!==key)return
  $('period').textContent=data.length?data[0].first_day+' → '+data[0].last_day+' · Position dans la vidéo':'Courbe encore indisponible'
  plot('curve',[data.map(p=>[p.x,p.y==null?null:p.y*100])],'Début','Fin',' %')
}
$('manual').onsubmit=async e=>{
  e.preventDefault()
  const key=selected
  await api('swipe',{...key,swipe:$('swipe').value===''?null:+$('swipe').value})
  if(selected===key)$('saved').textContent='Enregistré'
  await load()
}
$('close').onclick=()=>{$('detail').hidden=true;selected=null}
$('days').onchange=load
$('filter').onchange=$('search').oninput=table
load()
