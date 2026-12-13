(() => {
  const $=s=>document.querySelector(s),currency=new Intl.NumberFormat('es-GT',{style:'currency',currency:'GTQ'});
  function message(el,text,success=false){el.textContent=text||'';el.classList.toggle('success',success);}
  async function api(url,options={}){const r=await fetch(url,{credentials:'same-origin',headers:{'Content-Type':'application/json',...(options.headers||{})},...options});const body=r.status===204?'':await r.text();let d=null;try{d=body?JSON.parse(body):null;}catch{}if(!r.ok){if((r.status===401||r.status===403)&&url!='/api/productos/sesion')setSignedIn(false);throw new Error(d?.mensaje||d?.detail||d?.title||`La solicitud falló (HTTP ${r.status}).`);}return d;}
  function setSignedIn(ok,name=''){$('#loginPanel').hidden=ok;$('#financeApp').hidden=!ok;$('#responsibleName').textContent=name;}
  function allocation(sales){const cents=Math.max(0,Math.round((Number(sales)||0)*100));const capital=Math.min(Math.floor((cents*61+1250)/2500)*25,cents);return{capital:capital/100,ganancia:(cents-capital)/100};}
  let cashItems=[],pendingClosings=[],financeBanks=[];
  function transferSales(){return Math.max(0,Number($('#bankTransferSales').value)||0);}
  function renderTransferBanks(banks){
    const select=$('#bankTransferBank'),current=select.value;
    select.replaceChildren(new Option('Selecciona banco',''));
    for(const bank of banks){const option=new Option(bank.nombre,bank.idBanco);select.add(option);}
    if(banks.some(bank=>String(bank.idBanco)===current))select.value=current;
    else{const matches=banks.filter(bank=>/bam/i.test(bank.nombre));if(matches.length===1)select.value=String(matches[0].idBanco);}
  }
  function selectedItems(){const selected=new Set([...document.querySelectorAll('[data-cash-outflow]:checked')].map(x=>x.value));return cashItems.filter(x=>selected.has(x.clave));}
  function selectedCarryovers(){return $('input[name="closingScope"]:checked')?.value==='include'?pendingClosings:[];}
  function carryoverTotal(closings){
    return closings.reduce((cents,x)=>cents+Math.round(Number(x.capitalNeto)*100)+Math.round(Number(x.gananciaNeta)*100),0)/100;
  }
  function updatePendingClosingSummary(){
    const total=carryoverTotal(pendingClosings),count=pendingClosings.length;
    const include=$('input[name="closingScope"][value="include"]');
    include.disabled=count===0;
    $('#pendingClosingSummary').textContent=count?count+' '+(count===1?'cierre pendiente':'cierres pendientes')+' · '+currency.format(total):'No hay cierres pendientes · Q 0.00';
    if (!count || !$('#totalCashCount').value || !$('input[name="closingScope"]:checked')) {
      $('input[name="closingScope"][value="' + (count ? 'include' : 'today') + '"]').checked = true;
    }
  }
  function depositPlan(capital, ganancia, bank, creditedCapital, creditedGain) {
    const today = (Fondos.centavos(capital) + Fondos.centavos(ganancia)) / 100;
    const total = (Fondos.centavos(today) + Fondos.centavos(carryoverTotal(pendingClosings))) / 100;
    const gain = pendingClosings.reduce((sum, c) => sum + Fondos.centavos(c.gananciaNeta), Fondos.centavos(ganancia)) / 100;
    const current = Fondos.calcular(financeBanks);
    const changes = [];
    if (bank && !$('#bankTransferIncluded').checked)
      changes.push({idBanco: bank.idBanco, capital: creditedCapital, ganancia: creditedGain});
    if (current) changes.push({idBanco: current.banrural, ganancia: gain});
    const next = Fondos.calcular(financeBanks, changes);
    let note = (total > 0 ? 'Después de depositar todo en Banrural · ' : 'Después del cierre · ') + Fondos.resumen(next, currency);
    if (next?.adicional) note += ' Se compensarán ' + currency.format(next.adicional) + ' automáticamente.';
    if (Fondos.centavos(gain) < 0 || Fondos.centavos(total) < Fondos.centavos(gain)) note = 'Un fondo queda negativo. Espera otro cierre para completar el depósito conjunto.';
    if (today < 0) note = 'El efectivo no cubre los Q250 fijos y los cierres incluidos. Revisa el conteo.';
    return { today, total, note };
  }
  function updateAllocation(){
    const countValue=$('#totalCashCount').value,hasCount=countValue!=='',counted=Number(countValue)||0,items=selectedItems(),carryovers=selectedCarryovers(),transfer=transferSales();
    const scopeChosen=Boolean($('input[name="closingScope"]:checked'));
    const outflows=items.reduce((sum,x)=>sum+Number(x.monto||0),0);
    const carryover=carryoverTotal(carryovers);
    const ready=scopeChosen&&hasCount,sales=ready?Fondos.centavos(counted+outflows-250-carryover+transfer)/100:0,parts=allocation(sales);
    const heldCapital=items.filter(x=>x.fondo==='Capital').reduce((sum,x)=>sum+Number(x.monto||0),0);
    const heldGain=items.filter(x=>x.fondo==='Ganancia').reduce((sum,x)=>sum+Number(x.monto||0),0);
    $('#closingCash').value=counted.toFixed(2);$('#cashOutflows').value=outflows.toFixed(2);
    $('#capitalOutflowTotal').textContent=currency.format(heldCapital);$('#gainOutflowTotal').textContent=currency.format(heldGain);
    $('#netSalesPreview').textContent=!scopeChosen?'Elige una opción':!hasCount?'Ingresa el total':currency.format(sales);
    const netCapital=parts.capital-heldCapital,netGain=parts.ganancia-heldGain;
    const creditedGain=Math.min(transfer,Math.max(0,netGain)),creditedCapital=transfer-creditedGain;
    const depositCapital=netCapital-creditedCapital,depositGain=netGain-creditedGain;
    const transferInvalid=transfer>Math.max(0,netGain)+Math.max(0,netCapital)+0.005;
    $('#capitalPreview').textContent=ready?currency.format(depositCapital):'—';
    $('#personalPreview').textContent=ready?currency.format(depositGain):'—';
    const bank=financeBanks.find(x=>String(x.idBanco)===$('#bankTransferBank').value);
    const plan = depositPlan(depositCapital, depositGain, bank, creditedCapital, creditedGain);
    const valid = ready && sales >= 0 && !transferInvalid && (!transfer || bank);
    $('#depositToday').textContent = valid && plan.today >= 0 ? currency.format(plan.today) : '—';
    $('#depositAll').textContent = valid && plan.today >= 0 ? currency.format(plan.total) : '—';
    $('#transferForecast').textContent = valid ? plan.note :
      ready && plan.today < 0 ? plan.note : transferInvalid ? 'Revisa la transferencia y las salidas antes de guardar.' : '';
    $('#bankTransferBank').required=transfer>0;
    $('#bankTransferHint').textContent=transfer<=0?'Si no recibiste ventas por transferencia, deja Q 0.00.':!bank?'Selecciona el banco donde recibiste '+currency.format(transfer)+'.':currency.format(transfer)+' ya está en '+bank.nombre+': se aplica primero a Ganancia ('+currency.format(creditedGain)+') y luego a Capital ('+currency.format(creditedCapital)+'). '+($('#bankTransferIncluded').checked?'Ya está en la conciliación; no se sumará otra vez al saldo.':'Se sumará al saldo del banco una sola vez.');
    $('#bankTransferHint').classList.toggle('bank-transfer-warning',transferInvalid);
    document.querySelectorAll('[data-cash-outflow]').forEach(box=>{
      const action=box.closest('.cash-outflow-item').querySelector('.cash-outflow-action');
      const item=cashItems.find(x=>x.clave===box.value);
      action.textContent=box.checked?'Incluida; se descuenta de '+(item?.fondo||'su fondo')+' al depositar.':'Resuelta; no se aplica de nuevo.';
    });
    $('#saveClosing').disabled=plan.today<0||!ready||sales<0||transferInvalid||(transfer>0&&!bank);
  }
  function renderCashOutflowDetails(items){
    const list=$('#cashOutflowDetails');list.replaceChildren();
    if(!items.length){const empty=document.createElement('p');empty.className='empty-state';empty.textContent='No hay salidas en efectivo pendientes.';list.append(empty);return;}
    for(const fund of ['Capital','Ganancia']){
      const groupItems=items.filter(x=>x.fondo===fund);if(!groupItems.length)continue;
      const group=document.createElement('section');group.className='outflow-fund-group outflow-'+(fund==='Capital'?'capital':'gain');
      const title=document.createElement('h3');title.textContent=fund;
      const rows=document.createElement('div');rows.className='outflow-fund-items';
      for(const item of groupItems){
        const row=document.createElement('label');row.className='cash-outflow-item';
        const check=document.createElement('input');check.type='checkbox';check.checked=true;check.value=item.clave;check.dataset.cashOutflow='1';check.addEventListener('change',updateAllocation);
        const info=document.createElement('span');info.className='cash-outflow-info';
        const heading=document.createElement('strong');heading.textContent=(item.concepto||'Salida')+' · '+currency.format(item.monto);
        const detail=document.createElement('small');
        const source=({Caja:'Caja de ventas',Capital:'Efectivo reservado',Ganancia:'Efectivo reservado'})[item.origen]||item.origen;
        detail.textContent=item.fecha+' · Salió de '+source;
        const action=document.createElement('small');action.className='cash-outflow-action';
        info.append(heading,detail,action);row.append(check,info);rows.append(row);
      }
      group.append(title,rows);list.append(group);
    }
  }  function renderClosings(items){const list=$('#closingAuditList');list.replaceChildren();$('#emptyClosings').hidden=items.length>0;for(const c of items){const row=document.createElement('article');row.className=`closing-audit-item${c.anulado?' closing-audit-reversed':''}`;const header=document.createElement('div');header.className='closing-audit-header';const title=document.createElement('strong');title.textContent=`Cierre · ${c.fecha}${c.anulado?' · REVERTIDO':''}`;const total=document.createElement('strong');total.className='closing-audit-total';total.textContent=currency.format(c.ventas);header.append(title,total);const split=document.createElement('div');split.className='closing-audit-split';const cap=document.createElement('span');cap.className='audit-capital';cap.textContent=`Capital ${currency.format(c.capital)}`;const gain=document.createElement('span');gain.className='audit-gain';gain.textContent=`Ganancia ${currency.format(c.ganancia)}`;split.append(cap,gain);const exits=document.createElement('small');exits.textContent=`Efectivo retenido: Capital ${currency.format(c.salidasCapital||0)} · Ganancia ${currency.format(c.salidasGanancia||0)}. Depósitos pendientes incluidos: ${currency.format(c.cierresPendientesIncluidos||0)}.${Number(c.ventasTransferencia||0)>0?' Transferencia recibida en '+(c.bancoTransferencia||'banco')+': '+currency.format(c.ventasTransferencia)+'.':''}`;const who=document.createElement('small');who.textContent=c.responsable||'Responsable no disponible';row.append(header,split,exits,who);if(c.anulado){const audit=document.createElement('small');audit.className='closing-audit-reversal';audit.textContent=`Motivo: ${c.motivoAnulacion||'No disponible'}${c.idCierreReemplazo?` · Reemplazado por cierre #${c.idCierreReemplazo}`:' · Pendiente de reemplazo'}`;row.append(audit);}list.append(row);}}
  async function loadClosings(){const p=new URLSearchParams({tipo:'Cierres'});if($('#auditFrom').value)p.set('desde',$('#auditFrom').value);if($('#auditTo').value)p.set('hasta',$('#auditTo').value);$('#auditMessage').textContent='Consultando cierres…';try{const d=await api(`/api/finanzas/cierres?${p}`);renderClosings(d.actividades||[]);$('#auditMessage').textContent=`Mostrando ${d.actividades?.length||0} cierres (máximo 10).`;}catch(e){$('#auditMessage').textContent=e.message;}}
  async function loadSummary(){try{const d=await api('/api/finanzas/resumen');$('#monthLabel').textContent=new Date(d.mes+'-01T12:00:00').toLocaleDateString('es-GT',{month:'long',year:'numeric'});financeBanks=d.bancos||[];renderTransferBanks(financeBanks);cashItems=(d.salidasEfectivoDetalle||[]).map(item=>({...item,fondo:item.fondo==='Ganancia'?'Ganancia':'Capital'}));pendingClosings=d.cierresPendientes||[];renderCashOutflowDetails(cashItems);updatePendingClosingSummary();const correction=d.correccionPendiente,notice=$('#correctionPendingNotice');notice.hidden=!correction;notice.textContent=correction?'Reversión pendiente: el cierre #'+correction.idCierreOriginal+' fue revertido. El próximo cierre guardado lo reemplazará y conservará el vínculo de auditoría.':'';updateAllocation();await loadClosings();message($('#pageMessage'),'');}catch(e){message($('#pageMessage'),e.message);}}
  $('#totalCashCount').addEventListener('input',updateAllocation);$('#bankTransferSales').addEventListener('input',updateAllocation);$('#bankTransferBank').addEventListener('change',updateAllocation);$('#bankTransferIncluded').addEventListener('change',updateAllocation);document.querySelectorAll('input[name="closingScope"]').forEach(radio=>radio.addEventListener('change',updateAllocation));$('#closingAuditForm').addEventListener('submit',e=>{e.preventDefault();loadClosings();});$('#refreshButton').addEventListener('click',loadSummary);
  $('#loginForm').addEventListener('submit',async e=>{e.preventDefault();try{const d=await api('/api/productos/sesion',{method:'POST',body:JSON.stringify({clave:new FormData(e.currentTarget).get('clave'),pagina:'finanzas.html'})});setSignedIn(true,d.nombre);await loadSummary();}catch(x){message($('#loginMessage'),x.message);}});
  $('#logoutButton').addEventListener('click',async()=>{try{await api('/api/productos/sesion',{method:'DELETE'});}catch{}setSignedIn(false);});
  $('#closingForm').addEventListener('submit',async e=>{
    e.preventDefault();
    const counted=Number($('#totalCashCount').value)||0,scope=$('input[name="closingScope"]:checked')?.value,transfer=transferSales(),bank=financeBanks.find(x=>String(x.idBanco)===$('#bankTransferBank').value);
    const items=selectedItems(),carryovers=selectedCarryovers(),outflows=items.reduce((sum,x)=>sum+Number(x.monto||0),0);
    const carryover=carryoverTotal(carryovers);
    const sales=Fondos.centavos(counted+outflows-250-carryover+transfer)/100,parts=allocation(sales);
    const heldCapital=items.filter(x=>x.fondo==='Capital').reduce((sum,x)=>sum+Number(x.monto||0),0);
    const heldGain=items.filter(x=>x.fondo==='Ganancia').reduce((sum,x)=>sum+Number(x.monto||0),0);
    if(!scope){message($('#pageMessage'),'Indica si el conteo incluye cierres anteriores.');return;}
    const netCapital=parts.capital-heldCapital,netGain=parts.ganancia-heldGain,transferGain=Math.min(transfer,Math.max(0,netGain)),transferCapital=transfer-transferGain;
    if(sales<0){message($('#pageMessage'),'El conteo no cubre el fondo fijo ni los cierres anteriores incluidos. Revisa el efectivo y la opción elegida.');return;}
    if(transfer>0&&!bank){message($('#pageMessage'),'Selecciona el banco donde recibiste las ventas por transferencia.');return;}
    if(transferCapital>Math.max(0,netCapital)+0.005){message($('#pageMessage'),'La transferencia supera lo que queda por depositar de Ganancia y Capital. Revisa el monto.');return;}
    const plan = depositPlan(netCapital-transferCapital, netGain-transferGain, bank, transferCapital, transferGain);
    if (plan.today < 0) { message($('#pageMessage'),plan.note); return; }
    const scopeLabel=scope==='include'?pendingClosings.length+' '+(pendingClosings.length===1?'cierre anterior':'cierres anteriores')+' · '+currency.format(carryover):'Solo efectivo de hoy y fondo fijo';
    const confirmed=await FinanceDialogs.confirm({
      eyebrow:'REVISA ANTES DE GUARDAR',
      title:'Confirmar cierre',
      details:[
        {label:'Efectivo contado en total',value:currency.format(counted)},
        {label:'Conteo',value:scopeLabel},
        {label:'Salidas de Capital',value:currency.format(heldCapital)},
        {label:'Salidas de Ganancia',value:currency.format(heldGain)},
        ...(transfer>0?[{label:'Venta ya recibida en '+bank.nombre,value:currency.format(transfer)}]:[]),
        {label:'Venta del día',value:currency.format(sales)},
        {label:'Capital pendiente de depositar',value:currency.format(netCapital-transferCapital)},
        {label:'Ganancia pendiente de depositar',value:currency.format(netGain-transferGain)},
        {label:'Efectivo de hoy para depositar',value:currency.format(plan.today)},
        {label:'Total con cierres pendientes',value:currency.format(plan.total)},
        {label:'Proyección',value:plan.note}
      ],
      note:'En caja quedan: Capital Q 150.00 · Ganancia Q 100.00.'+(transfer>0?( $('#bankTransferIncluded').checked?' La transferencia ya aparece en la conciliación; no moverá el saldo del banco.':' La transferencia se sumará al saldo del banco una sola vez.') :''),
      confirmText:'Guardar cierre'
    });
    if(!confirmed)return;
    $('#saveClosing').disabled=true;
    const capitalCount=Math.min(counted,150),gainCount=Math.min(Math.max(counted-capitalCount,0),100),salesCount=Math.max(counted-capitalCount-gainCount,0);
    try{
      const r=await api('/api/finanzas/cierres',{method:'POST',body:JSON.stringify({efectivoInicial:250,efectivoContado:counted,salidasEfectivoEsperadas:outflows,salidasVisibles:cashItems.map(x=>x.clave),salidasAjustar:items.map(x=>x.clave),cierresDepositoVisibles:pendingClosings.map(x=>x.id),cierresDepositoIncluidos:carryovers.map(x=>x.id),capitalContado:capitalCount,gananciaContada:gainCount,efectivoVentasContado:salesCount,ventasTransferencia:transfer,idBancoTransferencia:transfer>0?bank.idBanco:null,transferenciaIncluidaConciliacion:transfer>0&&$('#bankTransferIncluded').checked})});
      const successMessage='Cierre guardado · Ventas '+currency.format(r.ventas)+' · Depósito de hoy '+currency.format(r.depositoHoy)+' · Total con pendientes '+currency.format(r.depositoTotal)+(transfer>0?' · Transferencia en '+bank.nombre+' '+currency.format(transfer):'')+' · Capital generado '+currency.format(r.capital)+' · Ganancia generada '+currency.format(r.personal)+(r.reemplazaCierre?' · reemplaza el cierre #'+r.reemplazaCierre:'')+'.';
      $('#totalCashCount').value='';$('#bankTransferSales').value='';$('#bankTransferIncluded').checked=false;document.querySelectorAll('input[name="closingScope"]').forEach(radio=>radio.checked=false);
      await loadSummary();
      message($('#pageMessage'),successMessage,true);
    }catch(x){message($('#pageMessage'),x.message);}finally{$('#saveClosing').disabled=false;}
  });
  (async()=>{try{const s=await api('/api/productos/sesion');if(s.autenticado){setSignedIn(true,s.nombre);await loadSummary();}else setSignedIn(false);}catch(e){setSignedIn(false);message($('#loginMessage'),e.message);}})();
})();
