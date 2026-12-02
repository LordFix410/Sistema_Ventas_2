(() => {
  const $ = selector => document.querySelector(selector);
  const currency = new Intl.NumberFormat('es-GT', { style: 'currency', currency: 'GTQ' });
  function message(element, text, success = false) { element.textContent = text || ''; element.classList.toggle('success', success); }
  function setSignedIn(ok, name = '') { $('#loginPanel').hidden = ok; $('#correctionApp').hidden = !ok; $('#responsibleName').textContent = name; }
  async function api(url, options = {}) {
    const response = await fetch(url, { credentials: 'same-origin', headers: { 'Content-Type': 'application/json', ...(options.headers || {}) }, ...options });
    const body = response.status === 204 ? '' : await response.text();
    let data = null; try { data = body ? JSON.parse(body) : null; } catch {}
    if (!response.ok) {
      if ((response.status === 401 || response.status === 403) && url !== '/api/productos/sesion') setSignedIn(false);
      throw new Error(data?.mensaje || data?.detail || data?.title || `La solicitud falló (HTTP ${response.status}).`);
    }
    return data;
  }
  function statusText(close) {
    if (close.revertido) return close.idReemplazo ? `Revertido · reemplazado por cierre #${close.idReemplazo}` : 'Revertido · falta guardar el reemplazo';
    if (close.depositado) return 'Incluido en un depósito';
    if (close.conciliado) return 'Incluido en una conciliación';
    if (close.tieneVentaTransferencia) return 'Tiene una venta por transferencia; no se puede revertir';
    return close.puedeRevertir ? 'Más reciente · disponible para corregir' : 'Cierre anterior · corrige primero los posteriores';
  }
  function renderClosings(closes) {
    const list = $('#closingList'); list.replaceChildren(); $('#emptyClosings').hidden = closes.length > 0;
    for (const close of closes) {
      const card = document.createElement('article'); card.className = `correction-closing-card${close.revertido ? ' is-reversed' : ''}`;
      const heading = document.createElement('div'); heading.className = 'correction-closing-heading';
      const title = document.createElement('strong'); title.textContent = `Cierre #${close.id} · ${close.fecha}`;
      const status = document.createElement('span'); status.className = close.puedeRevertir ? 'correction-status status-ready' : 'correction-status'; status.textContent = statusText(close);
      heading.append(title, status);
      const totals = document.createElement('div'); totals.className = 'correction-closing-totals';
      for (const [label, amount, css] of [['Ventas', close.ventas, ''], ['Capital', close.capital, 'audit-capital'], ['Ganancia', close.ganancia, 'audit-gain']]) {
        const block = document.createElement('div'); const caption = document.createElement('small'); caption.textContent = label; const value = document.createElement('strong'); value.className = css; value.textContent = currency.format(amount); block.append(caption, value); totals.append(block);
      }
      const details = document.createElement('p'); details.className = 'correction-closing-details';
      details.textContent = `Salidas retenidas: Capital ${currency.format(close.salidasCapital)} · Ganancia ${currency.format(close.salidasGanancia)} · cierres pendientes incluidos ${currency.format(close.cierresPendientesIncluidos)}. ${close.responsable || 'Responsable no disponible'}.`;
      card.append(heading, totals, details);
      if (close.revertido) {
        const audit = document.createElement('p'); audit.className = 'correction-audit-detail';
        audit.textContent = `Motivo: ${close.motivoReversion || 'No disponible'} · ${close.fechaReversion || ''} · ${close.usuarioReversion || 'Usuario no disponible'}`;
        card.append(audit);
      }
      if (close.puedeRevertir) {
        const actions = document.createElement('div'); actions.className = 'correction-closing-actions';
        const button = document.createElement('button'); button.type = 'button'; button.className = 'button button-danger-quiet'; button.textContent = 'Revertir este cierre';
        button.addEventListener('click', () => reverseClose(close, button)); actions.append(button); card.append(actions);
      }
      list.append(card);
    }
  }
  async function loadHistory() {
    $('#historyMessage').textContent = 'Consultando cierres…';
    try { const data = await api('/api/finanzas/correcciones-cierres'); renderClosings(data.cierres || []); $('#historyMessage').textContent = `Mostrando ${data.cierres?.length || 0} cierres (máximo 100).`; }
    catch (error) { $('#historyMessage').textContent = error.message; }
  }
  async function reverseClose(close, button) {
    const form = await FinanceDialogs.form({
      eyebrow: 'REVERSIÓN AUDITABLE', title: `Revisar cierre #${close.id}`,
      message: 'Solo revierte si confirmaste que el efectivo contado quedó mal. El cierre original se conservará en el historial.',
      fields: [{ name: 'motivo', label: 'Motivo de la corrección', multiline: true, placeholder: 'Ej.: se mezcló efectivo de un depósito pendiente con las ventas del día', required: true }],
      note: 'No se modificará ningún banco. El siguiente cierre guardado quedará enlazado como reemplazo.', confirmText: 'Continuar'
    });
    const reason = form?.motivo?.trim(); if (!reason) return;
    const confirmed = await FinanceDialogs.confirm({
      eyebrow: 'CONFIRMACIÓN FINAL', title: 'Revertir cierre',
      details: [{ label: 'Cierre', value: `#${close.id} · ${close.fecha}` }, { label: 'Ventas registradas', value: currency.format(close.ventas) }, { label: 'Motivo', value: reason }],
      note: 'Esta reversión solo se permite una vez. Si el cierre fue depositado, conciliado o registra una venta por transferencia, no se permitirá.',
      confirmText: 'Revertir cierre', danger: true
    });
    if (!confirmed) return;
    button.disabled = true;
    try { const result = await api(`/api/finanzas/correcciones-cierres/${close.id}/revertir`, { method: 'POST', body: JSON.stringify({ motivo: reason }) }); message($('#pageMessage'), result.mensaje, true); await loadHistory(); }
    catch (error) { message($('#pageMessage'), error.message); button.disabled = false; }
  }
  $('#loginForm').addEventListener('submit', async event => {
    event.preventDefault();
    try { const result = await api('/api/productos/sesion', { method: 'POST', body: JSON.stringify({ clave: new FormData(event.currentTarget).get('clave'), pagina: 'corregir-cierres.html' }) }); setSignedIn(true, result.nombre); await loadHistory(); }
    catch (error) { message($('#loginMessage'), error.message); }
  });
  $('#logoutButton').addEventListener('click', async () => { try { await api('/api/productos/sesion', { method: 'DELETE' }); } catch {} setSignedIn(false); });
  $('#refreshButton').addEventListener('click', loadHistory);
  (async () => { try { const session = await api('/api/productos/sesion'); if (session.autenticado) { setSignedIn(true, session.nombre); await loadHistory(); } else setSignedIn(false); } catch (error) { setSignedIn(false); message($('#loginMessage'), error.message); } })();
})();
