(() => {
  const $ = selector => document.querySelector(selector);
  const currency = new Intl.NumberFormat('es-GT', { style: 'currency', currency: 'GTQ' });
  const today = () => { const d = new Date(); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`; };
  const monthStart = () => `${today().slice(0, 7)}-01`;
  let catalog = { gastos: [], bancos: [] };
  let pendingConfirmation = null, editing = null, saving = false;
  function available(bank) {
    return Number(bank.disponible) + (editing?.idBanco === bank.id ? Number(editing.monto) : 0);
  }

  function message(text, success = false) {
    $('#pageMessage').textContent = text || '';
    $('#pageMessage').classList.toggle('success', success);
  }

  async function api(url, options = {}) {
    const response = await fetch(url, { credentials: 'same-origin', headers: { 'Content-Type': 'application/json', ...(options.headers || {}) }, ...options });
    const data = response.status === 204 ? null : await response.json().catch(() => ({}));
    if (!response.ok) {
      if ((response.status === 401 || response.status === 403) && url !== '/api/productos/sesion') show(false);
      throw new Error(data?.mensaje || data?.detail || data?.title || `No se pudo completar la solicitud (HTTP ${response.status}).`);
    }
    return data;
  }

  function show(signedIn, name = '') {
    $('#loginPanel').hidden = signedIn;
    $('#moduleApp').hidden = !signedIn;
    $('#responsibleName').textContent = name;
  }

  function renderExpenseOptions() {
    const select = $('#expenseSelect');
    select.replaceChildren(new Option('Selecciona el gasto', ''));
    const expenses = [...catalog.gastos].sort((a, b) => a.nombre.localeCompare(b.nombre, 'es', { sensitivity: 'base' }));
    for (const expense of expenses) {
      const option = new Option(expense.saldo > 0 ? expense.nombre : `${expense.nombre} · cubierto`, expense.idPeriodo > 0 ? `period:${expense.idPeriodo}` : `inactive:${expense.id}`);
      option.dataset.name = expense.nombre;
      option.dataset.balance = String(expense.saldo);
      option.dataset.periodId = String(expense.idPeriodo);
      if (expense.idPeriodo <= 0) option.disabled = true;
      select.add(option);
    }
    const rows=$('#splitRows');
    rows.replaceChildren();
    if(expenses.filter(x=>x.idPeriodo>0).length>1){
      select.add(new Option('Varias cuotas · un comprobante','split'));
      for(const item of expenses.filter(x=>x.idPeriodo>0)){
        const label=document.createElement('label'),input=document.createElement('input');
        input.type='number';input.inputMode='decimal';input.step='0.01';input.min='0';input.placeholder='0.00';
        input.dataset.period=item.idPeriodo;input.dataset.name=item.nombre;
        label.textContent=item.nombre;label.append(input);rows.append(label);
      }
    }
    select.add(new Option('Otros', 'other'));
  }

  function addBankOption(source, expectedName, label, id) {
    const bank = catalog.bancos.find(item => item.nombre.toLocaleUpperCase('es-GT').includes(expectedName));
    const container = $(`#${id}`);
    const input = container.querySelector('input');
    container.hidden = !bank;
    if (!bank || input.dataset.bankId !== String(bank.id) || available(bank) <= 0) input.checked = false;
    if (!bank) { input.disabled = true; return; }
    input.dataset.bankId = String(bank.id);
    input.disabled = available(bank) <= 0;
    input.title = input.disabled ? `Saldo disponible: ${currency.format(available(bank))}` : '';
    container.querySelector('span').textContent = `${label} · ${currency.format(available(bank))}`;
  }

  function splitAmounts(){
    return [...document.querySelectorAll('#splitRows input')].filter(i=>Number(i.value)>0)
      .map(i=>({periodo:Number(i.dataset.period),monto:Number(i.value),nombre:i.dataset.name}));
  }
  function splitBalance(){
    const cents=Math.round(Number($('#expenseForm').elements.monto.value)*100);
    return cents-splitAmounts().reduce((sum,x)=>sum+Math.round(x.monto*100),0);
  }
  $('#expenseForm').addEventListener('input',()=>{
    $('#splitBalance').textContent='Sin distribuir · '+currency.format(splitBalance()/100);
  });
  function syncExpense() {
    const split=$('#expenseSelect').value==='split';
    $('#splitFields').hidden=$('#splitFields').disabled=!split;
    $('#splitBalance').textContent='Sin distribuir · '+currency.format(splitBalance()/100);
    const selected = $('#expenseSelect').selectedOptions[0];
    const isOther = selected?.value === 'other';
    $('#otherConceptField').hidden = !isOther;
    $('#conceptInput').required = !!isOther;
    $('#conceptInput').disabled = !isOther;
    $('#selectedConcept').hidden = !selected || !selected.dataset.name || isOther;
    $('#selectedConcept').textContent = selected?.dataset.name ? `Concepto: ${selected.dataset.name}` : '';
    if (selected?.dataset.originalPeriod) {
      $('#expenseSelectHelp').textContent = 'Conserva la fecha dentro del período original.';
      return;
    }
    const saldo = Number(selected?.dataset.balance || 0);
    $('#expenseSelectHelp').textContent = selected?.dataset.name
      ? (saldo > 0 ? `Pendiente estimado: ${currency.format(saldo)}. Puedes registrar un monto mayor.` : 'Ya está cubierto. Puedes registrar otro pago.')
      : 'Los gastos están en orden alfabético. Elige Otros para escribir un concepto.';
  }

  function selectedPayer() { return $('[name="origenPago"]:checked')?.value || ''; }

  function syncPayer() {
    const source = selectedPayer();
    const bank = source === 'BAM' || source === 'Banrural';
    $('#receiptField').hidden = !bank;
    $('#receiptInput').required = bank;
    $('#receiptInput').disabled = !bank;
    const help = {
      Caja: 'La salida de Caja aparecerá en el próximo cierre. Si ya la resolviste, podrás desmarcarla allí para no ajustarla otra vez.',
      Ganancia: 'Salió del efectivo reservado de Ganancia. Aparecerá en el cierre para ajustar el fondo y el depósito.',
      Capital: 'Salió del efectivo reservado de Capital. Aparecerá en el cierre para ajustar el fondo y el depósito.',
      BAM: 'Se validará y descontará del saldo bancario de BAM · Ganancia.',
      Banrural: 'Se validará y descontará del saldo bancario de Banrural · Capital.'
    };
    $('#expenseHelp').textContent = help[source] || 'Elige el origen del pago para continuar.';
  }

  function sourceLabel(source) {
    return ({ Caja: 'Caja de ventas', Ganancia: 'Ganancia en efectivo', Capital: 'Capital en efectivo', BAM: 'BAM · Ganancia', Banrural: 'Banrural · Capital' })[source] || source;
  }

  function renderHistory(items) {
    const list = $('#movementList');
    list.replaceChildren();
    if (!items.length) {
      const empty = document.createElement('p');
      empty.className = 'empty-state';
      empty.textContent = 'Todavía no hay salidas registradas.';
      list.append(empty);
      return;
    }
    for (const item of items) {
      const row = document.createElement('article');
      row.className = 'closing-audit-item';
      const heading = document.createElement('div');
      heading.className = 'closing-audit-header';
      const title = document.createElement('strong');
      title.textContent = `${item.fecha} · ${item.concepto || 'Salida'}`;
      const amount = document.createElement('strong');
      amount.className = 'closing-audit-total';
      amount.textContent = currency.format(item.monto);
      heading.append(title, amount);
      const detail = document.createElement('span');
      detail.textContent = `${sourceLabel(item.origen) || 'Origen no disponible'}${item.comprobante ? ` · Ref. ${item.comprobante}` : ''}`;
      const meta = document.createElement('small');
      meta.textContent = `${item.bloqueo || 'Registrada'}${item.responsable ? ` · ${item.responsable}` : ''}`;
      row.append(heading, detail, meta);
      if (!item.bloqueo) {
        const actions = document.createElement('div');
        actions.className = 'dialog-actions';
        for (const label of ['Editar', 'Anular']) {
          const button = document.createElement('button');
          button.type = 'button';
          button.className = 'button button-quiet';
          button.textContent = label;
          button.onclick = () => {
            if (editing) { message('Termina o descarta la edición actual.'); $('#expenseForm').scrollIntoView(); return; }
            if (label === 'Editar') editExpense(item);
            else {
              pendingConfirmation = { cancelKey: item.clave, amount: item.monto, expenseName: item.concepto,
                source: item.origen, receipt: item.comprobante, date: item.fecha };
              openConfirmation(pendingConfirmation);
            }
          };
          actions.append(button);
        }
        row.append(actions);
      }
      list.append(row);
    }
  }

  function renderBanks() {
    addBankOption('BAM', 'BAM', 'BAM · Ganancia', 'bamOption');
    addBankOption('Banrural', 'BANRURAL', 'Banrural · Capital', 'banruralOption');
  }

  function resetEntry() {
    editing = null;
    $('#expenseForm').reset();
    $('#expenseSelect').querySelector('[data-original-period]')?.remove();
    $('#expenseDate').value = today();
    $('#expenseDate').min = monthStart();
    $('#saveExpense').textContent = 'Revisar salida';
    $('#cancelEdit').hidden = true;
    $('#refreshButton').disabled = false;
    renderBanks();
    syncExpense();
    syncPayer();
  }

  function editExpense(item) {
    resetEntry();
    editing = item;
    renderBanks();
    $('#expenseDate').min = item.fecha < monthStart() ? item.fecha : monthStart();
    $('#expenseDate').value = item.fecha;
    $('#expenseForm').elements.monto.value = item.monto;
    if (item.periodo && !$('#expenseSelect').querySelector('option[value="period:' + item.periodo + '"]')) {
      const option = new Option(item.concepto + ' · período original', 'period:' + item.periodo);
      Object.assign(option.dataset, { name: item.concepto, periodId: String(item.periodo), originalPeriod: 'true' });
      $('#expenseSelect').add(option);
    }
    $('#expenseSelect').value = item.periodo ? 'period:' + item.periodo : 'other';
    $('#conceptInput').value = item.periodo ? '' : item.concepto;
    $('#receiptInput').value = item.comprobante;
    for (const input of document.querySelectorAll('[name="origenPago"]')) {
      input.checked = !input.disabled && input.value === item.origen && (!item.idBanco || Number(input.dataset.bankId) === item.idBanco);
    }
    syncExpense();
    syncPayer();
    $('#saveExpense').textContent = 'Revisar cambios';
    $('#cancelEdit').hidden = false;
    $('#refreshButton').disabled = true;
    message('Editando ' + item.concepto + ' · ' + currency.format(item.monto) + ' · ' + sourceLabel(item.origen));
    $('#pageMessage').scrollIntoView();
  }

  const fixedUrl='/api/finanzas/operaciones/salidas/fijas';
  const fixedForm=$('#fixedForm'), fields=fixedForm.elements;
  let fixedMonth=today().slice(0,7), currentFixed=null, fixedBusy=false;
  function previewFixed(){
    const monthIndex=value=>Number(value.slice(0,4))*12+Number(value.slice(5));
    const n=monthIndex(fields.fin.value)-monthIndex(fields.inicio.value)+1;
    fields.fin.min=fields.inicio.value;
    $('#fixedPreview').textContent=fields.inicio.value && fields.fin.value && n>0
      ? n+' cuotas · '+currency.format(n*Number(fields.monto.value))+' en el plazo completo. No se generan cobros retroactivos.'
      : 'La programación empieza como mínimo en el mes actual. Los pagos anteriores se conservan.';
  }
  function openFixed(item){
    currentFixed=item;
    fixedForm.reset();
    $('#fixedTitle').textContent=!item?'Nueva cuota':item.activo?'Editar cuota':'Reactivar cuota';
    fields.nombre.value=item?.nombre||'';
    fields.monto.value=item?.monto??'';
    fields.dia.value=item?.dia??'';
    fields.inicio.value=item?.inicio||fixedMonth;
    fields.fin.value=item?.fin||'';
    $('#applyRow').hidden=!item || !item.cuota;
    fields.aplicar.checked=!item?.pagado;
    $('#fixedError').textContent='';
    previewFixed();
    $('#fixedDialog').showModal();
  }
  async function loadFixed(){
    const data=await api(fixedUrl);
    fixedMonth=data.mes;
    const list=$('#fixedList');
    list.replaceChildren();
    $('#fixedCount').textContent=currency.format(data.gastos.reduce((sum,x)=>sum+x.cuota,0))+' este mes';
    for(const item of data.gastos){
      const row=document.createElement('article'),detail=document.createElement('div');
      const name=document.createElement('strong'),info=document.createElement('small');
      name.textContent=item.nombre+' · '+currency.format(item.monto);
      const status=!item.activo?'Archivada':item.fin && item.fin<fixedMonth?'Finalizada':item.inicio>fixedMonth?'Programada':'Vigente';
      info.textContent=[status,item.inicio||'Anterior',item.fin?'hasta '+item.fin:'sin fin',item.dia?'día '+item.dia:'sin día fijo',
        'Este mes '+currency.format(item.cuota)+' · pagado '+currency.format(item.pagado)].join(' · ');
      detail.append(name,info);
      const edit=document.createElement('button');
      edit.type='button';edit.className='button button-quiet';edit.textContent=item.activo?'Editar':'Reactivar';
      edit.onclick=()=>openFixed(item);
      row.append(detail,edit);
      if(item.activo){
        const archive=document.createElement('button');
        archive.type='button';archive.className='button button-quiet';archive.textContent='Archivar';
        archive.onclick=()=>{
          if(confirm('¿Archivar '+item.nombre+'? Se detienen las próximas cuotas. La actual se conserva si tiene pagos.')) saveFixed({...item,activo:false});
        };
        row.append(archive);
      }
      list.append(row);
    }
    if(!data.gastos.length)list.textContent='Aún no hay cuotas.';
  }
  async function saveFixed(payload){
    if(fixedBusy)return;
    const dialog=$('#fixedDialog');
    const status=dialog.open?$('#fixedError'):$('#fixedMessage');
    status.textContent='';
    fixedBusy=true;
    $('#fixedSave').disabled=$('#fixedBack').disabled=true;
    try{
      await api(fixedUrl,{method:'POST',body:JSON.stringify(payload)});
      dialog.close();
      $('#fixedMessage').textContent=payload.activo?'Cuota guardada.':'Cuota archivada.';
      await refresh();
    }catch(error){status.textContent=error.message;}
    finally{fixedBusy=false;$('#fixedSave').disabled=$('#fixedBack').disabled=false;}
  }
  $('#newFixed').onclick=()=>openFixed(null);
  $('#fixedBack').onclick=()=>$('#fixedDialog').close();
  $('#fixedDialog').oncancel=e=>{if(fixedBusy)e.preventDefault();};
  fixedForm.oninput=previewFixed;
  fixedForm.onkeydown=e=>{if(e.key==='Enter' && e.target.tagName==='INPUT')e.preventDefault();};
  fixedForm.onsubmit=e=>{
    e.preventDefault();
    saveFixed({id:currentFixed?.id||0,nombre:fields.nombre.value.trim(),monto:Number(fields.monto.value),
      dia:fields.dia.value?Number(fields.dia.value):null,inicio:fields.inicio.value,fin:fields.fin.value||null,
      activo:true,actualizarMes:fields.aplicar.checked});
  };
  if(location.hash==='#fijas')$('#fijas').open=true;

  async function refresh() {
    try {
      const previous=$('#expenseSelect').value;
      catalog = await api('/api/finanzas/operaciones/salidas/catalogo');
      renderExpenseOptions();
      if(previous && [...$('#expenseSelect').options].some(x=>x.value===previous))$('#expenseSelect').value=previous;
      await loadFixed().catch(error=>{ $('#fixedMessage').textContent=error.message; });
      renderBanks();
      renderHistory(await api('/api/finanzas/salidas/recientes'));
      $('#expenseDate').min = monthStart();
      $('#expenseDate').max = today();
      syncExpense();
      syncPayer();
      message('');
    } catch (error) { message(error.message); }
  }

  function prepareConfirmation(form) {
    const values = new FormData(form);
    const selected = $('#expenseSelect').selectedOptions[0];
    const source = values.get('origenPago');
    const isOther = selected?.value === 'other';
    const amount = Number(values.get('monto'));
    const split=selected?.value==='split';
    const portions=split?splitAmounts():[];
    if(split && (portions.length<2 || splitBalance()!==0)){
      message('Distribuye el total entre al menos dos cuotas.');
      $('#splitBalance').textContent='Revisa la distribución · Diferencia '+currency.format(splitBalance()/100);
      $('#splitFields').scrollIntoView({block:'center'});
      return null;
    }
    const expenseName = split ? portions.map(p=>p.nombre+' '+currency.format(p.monto)).join(' · ') : isOther ? String(values.get('concepto') || '').trim() : selected?.dataset.name;
    if (!source) { message('Selecciona de dónde salió el dinero.'); return null; }
    if (!Number.isFinite(amount) || amount <= 0) { message('Escribe un monto mayor que cero.'); return null; }
    if (!selected?.value) { message('Selecciona de qué fue el gasto.'); return null; }
    if (!isOther && !split && (!selected.dataset.periodId || Number(selected.dataset.periodId) <= 0)) { message('Ese gasto no tiene período activo.'); return null; }
    if (isOther && (!expenseName || expenseName.length > 150)) { message('Describe el gasto Otros (máximo 150 caracteres).'); return null; }
    if ((source === 'BAM' || source === 'Banrural') && !String(values.get('comprobante') || '').trim()) { message('Escribe el número de boleta o referencia bancaria.'); return null; }
    const bank = source === 'BAM' || source === 'Banrural';
    const selectedBank = bank ? catalog.bancos.find(item => item.nombre.toLocaleUpperCase('es-GT').includes(source === 'BAM' ? 'BAM' : 'BANRURAL')) : null;
    if (bank && (!selectedBank || available(selectedBank) < amount)) { message(`El saldo disponible de ${source} no alcanza para esta salida.`); return null; }
    return {
      amount,
      expenseName,
      source,
      fund: source === 'Capital' || source === 'Banrural' || (source === 'Caja' && isOther) ? 'Capital' : 'Ganancia',
      receipt: String(values.get('comprobante') || '').trim(),
      bankId: bank ? selectedBank.id : null,
      periodId: split ? portions[0].periodo : isOther ? 0 : Number(selected.dataset.periodId),
      date: values.get('fecha'),
      payload: {
        reemplaza: editing?.clave ?? null,
        origenPago: source,
        idBanco: bank ? selectedBank.id : null,
        distribucion: split ? portions.map(({periodo,monto})=>({periodo,monto})) : null,
        idPeriodoGastoPersonal: split ? portions[0].periodo : isOther ? 0 : Number(selected.dataset.periodId),
        monto: amount,
        fecha: values.get('fecha'),
        concepto: split ? null : expenseName,
        comprobante: String(values.get('comprobante') || '').trim()
      }
    };
  }

  function openConfirmation(data) {
    $('#confirmAmount').textContent = currency.format(data.amount);
    $('#confirmExpense').textContent = data.expenseName;
    $('#confirmPayer').textContent = sourceLabel(data.source);
    $('#confirmReceiptRow').hidden = !data.receipt;
    $('#confirmReceipt').textContent = data.receipt;
    const effect = {
      Caja: 'Se registrará desde Caja. El cierre mostrará el gasto y te permitirá marcarlo si ya quedó resuelto.',
      Capital: 'Se registrará desde el efectivo de Capital y aparecerá como ajuste en el cierre.',
      Ganancia: 'Se registrará desde el efectivo de Ganancia y aparecerá como ajuste en el cierre.',
      BAM: 'Se validará el saldo y se descontará directamente de BAM · Ganancia.',
      Banrural: 'Se validará el saldo y se descontará directamente de Banrural · Capital.'
    };
    $('#confirmEffect').textContent = `${effect[data.source]} Fondo del gasto: ${data.fund}.`;
    const action = data.cancelKey ? 'Anular salida' : editing ? 'Guardar cambios' : 'Confirmar salida';
    $('#confirmTitle').textContent = action + ' · ' + data.date;
    $('#confirmExpenseSave').textContent = action;
    $('#saveError').textContent = '';
    if (data.cancelKey) $('#confirmEffect').textContent = 'Se revertirá el importe en el sistema. El registro quedará marcado como anulado. Esto no cancela una transferencia real.';
    else if (editing) $('#confirmEffect').textContent = 'Reemplaza ' + editing.concepto + ' de ' + sourceLabel(editing.origen) + ' por ' + currency.format(editing.monto) + '. ' + $('#confirmEffect').textContent;
    $('#confirmDialog').showModal();
    $('#cancelExpense').focus();
    return data;
  }

  async function save(data) {
    if (saving) return;
    saving = true;
    $('#confirmExpenseSave').disabled = $('#cancelExpense').disabled = true;
    try {
      if (data.cancelKey) await api('/api/finanzas/salidas/' + data.cancelKey + '/anular', { method: 'POST' });
      else await api('/api/finanzas/salidas', { method: 'POST', body: JSON.stringify(data.payload) });
      const result = data.cancelKey ? 'Salida anulada.' : editing ? 'Salida corregida.' : 'Salida registrada.';
      $('#confirmDialog').close();
      pendingConfirmation = null;
      resetEntry();
      await refresh();
      if (!$('#pageMessage').textContent) message(result, true);
      $('#pageMessage').scrollIntoView();
    } catch (error) { $('#saveError').textContent = error.message; }
    finally { saving = false; $('#confirmExpenseSave').disabled = $('#cancelExpense').disabled = false; }
  }

  $('#loginForm').addEventListener('submit', async event => {
    event.preventDefault();
    try {
      const data = await api('/api/productos/sesion', { method: 'POST', body: JSON.stringify({ clave: new FormData(event.currentTarget).get('clave'), pagina: 'salidas.html' }) });
      show(true, data.nombre);
      await refresh();
    } catch (error) { $('#loginMessage').textContent = error.message; }
  });
  $('#logoutButton').addEventListener('click', async () => { try { await api('/api/productos/sesion', { method: 'DELETE' }); } catch {} resetEntry(); show(false); });
  $('#refreshButton').addEventListener('click', refresh);
  $('#expenseSelect').addEventListener('change', syncExpense);
  document.querySelectorAll('[name="origenPago"]').forEach(input => input.addEventListener('change', syncPayer));
  $('#cancelEdit').onclick = () => { resetEntry(); message(''); };
  const expenseForm = $('#expenseForm');
  expenseForm.addEventListener('keydown', event => {
    if (event.key !== 'Enter' || event.isComposing || !event.target.matches('input[type=number], input[type=text], input:not([type])')) return;
    event.preventDefault();
    const fields = [...expenseForm.querySelectorAll('input,select,#saveExpense')]
      .filter(field => !field.disabled && field.getClientRects().length);
    const index = fields.indexOf(event.target);
    if (index >= 0 && !event.repeat) fields[index + 1]?.focus();
  });
  expenseForm.addEventListener('submit', event => event.preventDefault());
  $('#confirmDialog').addEventListener('cancel', event => { if (saving) event.preventDefault(); });
  $('#confirmDialog').addEventListener('keydown', event => {
    if (event.key === 'Enter') event.preventDefault();
  });
  $('#saveExpense').addEventListener('click', () => {
    const form = $('#expenseForm');
    if (!selectedPayer()) {
      $('#expenseHelp').textContent = 'Selecciona de dónde salió el dinero antes de continuar.';
      $('#payerOptions input:enabled')?.focus();
      $('#payerOptions').scrollIntoView({ block: 'center' });
      return;
    }
    if (!form.reportValidity()) return;
    const data = prepareConfirmation(form);
    if (data) { pendingConfirmation = data; openConfirmation(data); }
  });
  $('#cancelExpense').addEventListener('click', () => { pendingConfirmation = null; $('#confirmDialog').close(); });
  $('#confirmExpenseSave').addEventListener('click', () => {
    if (pendingConfirmation) save(pendingConfirmation);
  });
  $('#expenseDate').value = today();
  $('#expenseDate').min = monthStart();
  $('#expenseDate').max = today();
  syncExpense();
  syncPayer();
  (async () => {
    try {
      const session = await api('/api/productos/sesion');
      if (session.autenticado) { show(true, session.nombre); await refresh(); }
      else show(false);
    } catch (error) { show(false); $('#loginMessage').textContent = error.message; }
  })();
})();
