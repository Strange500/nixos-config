const assert=require('node:assert')
class Element{
 constructor(t){this.children=[];this.style={setProperty(){}};this.value='';this.clientWidth=600}
 append(e){this.children.push(e)}
 add(e){this.append(e)}
 replaceChildren(...e){this.children=e}
 getContext(){return new Proxy({measureText:()=>({width:5})},{get:(t,k)=>t[k]||(()=>{})})}
 scrollIntoView(){}
}
global.Option=Element;global.devicePixelRatio=1;global.window={}
const els={}
global.document={createElement:t=>new Element(t),getElementById:k=>els[k]??=new Element(k)}
document.getElementById('days').value=28
let calls=[]
global.fetch=async(_,o)=>{
 const call=JSON.parse(o.body);calls.push(call)
 return {ok:true,headers:{get:()=>'application/json'},json:async()=>({overview:{start:'2026-12-01',end:'2026-12-28',rows:['a','b','c'].flatMap(account=>['','vid'].map(publication=>({account,publication,title:'demo',views:42}))),trend:[{account:'a',day:'2026-12-02',views:12}]},retention:[{x:.1,y:1},{x:.5,y:.6}],swipe:{}}[call.name])}
}
require(process.cwd()+'/ui.js')
setImmediate(async()=>{
 assert.equal(els.cards.children.length,3)
 await els.list.children[0].children[0].children[0].onclick()
 els.swipe.value='23.4'
 await els.manual.onsubmit({preventDefault(){}})
 assert.equal(calls[2].args.swipe,23.4)
 console.log('UI OK')
})
