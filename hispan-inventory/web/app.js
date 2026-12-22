const $=s=>document.querySelector(s);
const state={data:null,selected:null,drag:null};
const icons={cash:'💵',water:'💧',sandwich:'🥪',bandage:'🩹',phone:'📱',lockpick:'🔧',weapon_pistol:'🔫'};
const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
function post(n,d={}){return fetch(`https://${GetParentResourceName()}/${n}`,{method:'POST',headers:{'Content-Type':'application/json; charset=UTF-8'},body:JSON.stringify(d)}).then(r=>r.json()).catch(()=>({ok:false}))}
function toast(m,k='success'){$('#toast').textContent=m;$('#toast').className=k+' show';setTimeout(()=>$('#toast').className='',2300)}
function itemAt(slot){return state.data?.items?.find(i=>i.slot===slot)}
const isGun=i=>i&&(i.type==='weapon'||i.type==='ammo');
const art=i=>`<span class="symbol"><img src="img/${esc(i.name)}.png" alt="" draggable="false" onerror="this.parentNode.textContent='${icons[i.name]||(i.type==='weapon'?'🔫':i.type==='ammo'?'🧰':'📦')}'"></span>`;
function slotHtml(slot,style=''){const it=itemAt(slot);return `<div class="slot ${it?'':'empty'} ${state.selected===slot?'selected':''}" data-slot="${slot}" draggable="${!!it}" style="${style}" title="${it?esc(it.label):'Hueco '+slot}">${slot<=state.data.hotbar?`<span class="number">${slot}</span>`:''}${it?art(it)+`<span class="qty">${it.type==='weapon'&&it.ammoItem?Number(it.metadata?.ammo||0):it.count}</span>`:''}</div>`}
function render(){const d=state.data;if(!d)return;
 const all=Array.from({length:d.slots},(_,i)=>i+1);
 const guns=all.filter(n=>isGun(itemAt(n))).slice(0,8);
 const ring=guns.concat(all.filter(n=>n>d.hotbar&&!itemAt(n))).slice(0,8);
 $('#hotbar').innerHTML=all.slice(0,d.hotbar).map(n=>slotHtml(n)).join('');
 $('#wheel').querySelectorAll('.slot').forEach(e=>e.remove());
 $('#wheel').insertAdjacentHTML('beforeend',ring.map((n,i)=>{const a=i*Math.PI/4;return slotHtml(n,`left:${50+39*Math.sin(a)}%;top:${50-39*Math.cos(a)}%`)}).join(''));
 $('#grid').innerHTML=all.filter(n=>n>d.hotbar&&!ring.includes(n)).map(n=>slotHtml(n)).join('');
 $('#weight').textContent=`${(d.weight/1000).toFixed(1)} / ${(d.maxWeight/1000).toFixed(1)} kg`;
 $('#bar').style.setProperty('--w',Math.min(100,d.weight/d.maxWeight*100)+'%');
 $('#pname').textContent=d.player?.name||'Jugador';$('#pid').textContent=d.player?'ID '+d.player.id:'';
 $('#cash').textContent='$'+Number(d.account.cash).toLocaleString('es-ES');$('#bank').textContent='$'+Number(d.account.bank).toLocaleString('es-ES');
 $('#hunger').textContent=(d.account.hunger??100)+'%';$('#thirst').textContent=(d.account.thirst??100)+'%';
 filterSlots();renderDetails()}
function renderDetails(){const it=itemAt(state.selected);['use','drop','give'].forEach(id=>$('#'+id).disabled=!it);
 const kind=!it?'':it.type==='weapon'?'Arma':it.type==='ammo'?'Munición':'Objeto';
 $('#use').textContent=!it?'Usar':it.type==='weapon'?'Equipar / Guardar':it.type==='ammo'?'Cargar':'Usar';
 $('#center').innerHTML=it?`<b>${esc(it.label)}</b>${kind}`:'';
 const row=(k,v)=>`<p>${k} <b>${v}</b></p>`;
 $('#itemdetails').innerHTML=it?`<h2>${esc(it.label)}</h2><small>${kind}</small>${row('Cantidad',it.count)}${row('Peso',(it.weight*it.count/1000).toFixed(2)+' kg')}${it.type==='weapon'&&it.ammoItem?row('Balas',Number(it.metadata?.ammo||0)):''}<em>${esc(it.description||'')}</em>`:'<em>Elige un objeto. Arrástralo a los accesos 1, 2 o 3 para usarlo con esas teclas.</em>'}
function refresh(){post('close');post('refresh')}
document.addEventListener('click',e=>{let s=e.target.closest('[data-slot]');if(s){state.selected=Number(s.dataset.slot);render();if(itemAt(state.selected)?.type==='weapon')post('use',{slot:state.selected});return}let money=e.target.closest('[data-money]');if(money){let amount=Number($('#moneyAmount').value);if(amount>0)post('money',{action:money.dataset.money,amount});return}});
document.addEventListener('dragstart',e=>{let s=e.target.closest('[data-slot]');if(s){state.drag=Number(s.dataset.slot);e.dataTransfer.setData('text/plain',String(state.drag))}});
document.addEventListener('dragover',e=>{let s=e.target.closest('[data-slot]');if(s){e.preventDefault();s.classList.add('dragover')}});
document.addEventListener('dragleave',e=>{let s=e.target.closest('[data-slot]');if(s)s.classList.remove('dragover')});
document.addEventListener('drop',e=>{let s=e.target.closest('[data-slot]');if(!s||!state.drag)return;e.preventDefault();let to=Number(s.dataset.slot);if(to!==state.drag)post('move',{from:state.drag,to,count:itemAt(state.drag)?.count||1});state.drag=null});
$('#use').onclick=()=>{if(state.selected)post('use',{slot:state.selected})};
const qty=()=>Math.floor(Number($('#qty').value))||itemAt(state.selected)?.count||1;
$('#drop').onclick=()=>{if(state.selected)post('drop',{slot:state.selected,count:qty()})};
$('#give').onclick=()=>{const target=Number($('#target').value);if(!(target>0))return toast('Escribe el ID del jugador','error');if(state.selected)post('give',{target,slot:state.selected,count:qty()})};
$('#holster').onclick=()=>post('holster');
document.addEventListener('keydown',e=>{if(e.key.toLowerCase()==='h'&&!e.repeat&&e.target.tagName!=='INPUT'&&!$('#app').classList.contains('hidden'))post('holster')});
$('#close').onclick=()=>post('close');
window.addEventListener('message',e=>{let m=e.data||{};if(m.type==='open'){$('#app').classList.remove('hidden')}if(m.type==='close')$('#app').classList.add('hidden');if(m.type==='state'){state.data=m.data;state.selected=null;render()}if(m.type==='notify')toast(m.message,m.kind)});
document.addEventListener('keydown',e=>{if(e.key==='Escape')post('close')});

function filterSlots(){const q=$('#search').value.toLowerCase();document.querySelectorAll('#grid .slot').forEach(el=>{const it=itemAt(Number(el.dataset.slot));el.classList.toggle('dim',!!q&&!it?.label.toLowerCase().includes(q))})}
$('#search').oninput=filterSlots;
document.addEventListener('click',e=>{
  const t=e.target.closest('[data-tab]');if(t){document.querySelectorAll('[data-tab]').forEach(x=>x.classList.toggle('on',x===t));$('#wheel').classList.toggle('hidden',t.dataset.tab!=='weapons');$('#items').classList.toggle('hidden',t.dataset.tab!=='items')}
  const w=e.target.closest('[data-wear]');if(w)post('clothing',{group:w.dataset.wear});
  const n=e.target.closest('[data-qty]');const it=itemAt(state.selected);if(n&&it)$('#qty').value=n.dataset.qty==='all'?it.count:Math.max(1,Math.floor(it.count/2));
  filterSlots();
});
window.addEventListener('message',e=>{if(e.data?.type==='clothing')document.querySelectorAll('[data-wear]').forEach(b=>b.classList.toggle('off',!!e.data.off[b.dataset.wear]))});

let shopId=null;
$('#shopclose').onclick=()=>post('close');
$('#shoplist').onclick=e=>{const b=e.target.closest('[data-buy]');if(b)post('buy',{shop:shopId,item:b.dataset.buy,count:Math.floor(Number($('#shopqty').value))||1,method:$('#paym').value})};
window.addEventListener('message',e=>{const m=e.data||{};
  if(m.type==='shop'){shopId=m.shop.id;$('#shopname').textContent=m.shop.label;$('#shoplist').innerHTML=m.shop.items.map(i=>`<button data-buy="${esc(i.name)}"><span>${esc(i.label)}</span><b>$${i.price}</b></button>`).join('');$('#shop').classList.remove('hidden');$('#app').classList.add('hidden')}
  if(m.type==='close'||m.type==='open')$('#shop').classList.add('hidden');
  if(m.type==='prompt'){$('#prompt').textContent=m.text||'';$('#prompt').classList.toggle('hidden',!m.text)}
});

const fit=()=>document.documentElement.style.setProperty('--z',Math.min(1,innerWidth/1120,innerHeight/660));addEventListener('resize',fit);fit();
