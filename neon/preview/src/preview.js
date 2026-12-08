const $=id=>document.getElementById(id);
let data=null;
const el=(tag,text,cls)=>{const node=document.createElement(tag);if(text!=null)node.textContent=text;if(cls)node.className=cls;return node;};
function render(){
 if(!data)return;
 const lang=$('lang').value, q=$('search').value.toLocaleLowerCase('pt-BR'), cat=$('category').value;
 const list=$('list');list.replaceChildren();
 for(const l of data.locais.filter(l=>(!cat||l.categoria_id===cat)&&l.nome.toLocaleLowerCase('pt-BR').includes(q))){
 const item=el('article',null,'item');item.append(el('h3',l.nome),el('span',data.categorias.find(c=>c.id===l.categoria_id)?.nome||l.tipo,'muted'));
 const tr=data.traducoes.find(t=>t.local_id===l.id&&t.idioma===lang);item.append(el('p',tr?.descricao||'Sem descrição neste idioma.'));
 item.append(el('small',l.logo_path?'Logo: '+l.logo_path:'Sem logo','muted'),el('small','Fotos referenciadas: '+data.fotos.filter(f=>f.local_id===l.id).length,'muted'));list.append(item);
 }
 if(!list.children.length)list.append(el('p','Nenhum local encontrado.'));
}
async function load(){
 $('status').className='';$('status').textContent='Verificando conexão…';$('detail').textContent='Consultando o Neon.';$('refresh').disabled=true;$('data').hidden=true;
 const start=performance.now();try{
 const response=await fetch('/api/neon-preview',{cache:'no-store'});const body=await response.json();if(!response.ok||body.backend!=='Neon PostgreSQL'||body.readOnly!==true)throw new Error(body.error||'Resposta inválida');
 data=body;$('status').textContent='Conexão Neon funcionando';$('status').className='ok';$('detail').textContent='Consulta real · '+Math.round(performance.now()-start)+' ms · '+new Date(body.checkedAt).toLocaleString('pt-BR');
 $('stats').replaceChildren();for(const [title,value] of [['Locais publicados',body.locais.length],['Categorias',body.categorias.length],['Traduções',body.traducoes.length],['Fotos referenciadas',body.fotos.length],['Marcadores visíveis',body.marcadores.length],['Mapas ativos',body.mapas.length]]){const card=el('div',null,'panel');card.append(el('span',title,'muted'),el('strong',value));$('stats').append(card);}
 $('category').replaceChildren(new Option('Todas as categorias',''));for(const c of body.categorias)$('category').append(new Option(c.nome||c.slug,c.id));
 $('map').replaceChildren();for(const m of body.marcadores){const p=el('span',null,'point');p.style.left=Math.max(0,Math.min(100,Number(m.x)*100))+'%';p.style.top=Math.max(0,Math.min(100,Number(m.y)*100))+'%';p.title=body.locais.find(l=>l.id===m.local_id)?.nome||'Marcador';$('map').append(p);}
 $('data').hidden=false;render();
 }catch(e){$('status').textContent='Conexão ainda não confirmada';$('status').className='warn';$('detail').textContent=e.message||'Falha de comunicação.';}finally{$('refresh').disabled=false;}
}
$('refresh').addEventListener('click',load);$('search').addEventListener('input',render);$('category').addEventListener('change',render);$('lang').addEventListener('change',render);load();