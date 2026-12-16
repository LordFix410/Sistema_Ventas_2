(() => {
  const $ = selector => document.querySelector(selector);
  const loginPanel = $('#loginPanel');
  const loginForm = $('#loginForm');
  const dashboardApp = $('#dashboardApp');
  const loginMessage = $('#loginMessage');
  const pageMessage = $('#pageMessage');
  const currency = new Intl.NumberFormat('es-GT', {style: 'currency', currency: 'GTQ'});
  const centTolerance = 0.005;

  const number = value => Number(value || 0);
  const money = value => currency.format(number(value));

  function message(element, text, success = false) {
    element.textContent = text || '';
    element.classList.toggle('success', success);
  }

  function setSignedIn(signedIn, name = '') {
    loginPanel.hidden = signedIn;
    dashboardApp.hidden = !signedIn;
    if (signedIn) $('#responsibleName').textContent = name;
    else { $('#bankRows').replaceChildren(); $('#dashboardApp').hidden=true; loginForm.reset(); $('#monthly').hidden=true; }
  }

  async function api(url, options = {}) {
    const response = await fetch(url, {
      credentials: 'same-origin',
      headers: {'Content-Type': 'application/json', ...(options.headers || {})},
      ...options
    });
    const data = response.status === 204 ? null : await response.json().catch(() => ({}));
    if (!response.ok) {
      const error = data?.mensaje || 'No se pudo consultar el resumen.';
      if ((response.status === 401 || response.status === 403) && url !== '/api/productos/sesion') {
        setSignedIn(false);
        message(loginMessage, error);
      }
      throw new Error(error);
    }
    return data;
  }

  function cell(className, label, value) {
    const box = document.createElement('div');
    box.className = 'cell ' + className + (number(value) === 0 ? ' is-zero' : '');
    const small = document.createElement('small');
    small.textContent = label;
    const bold = document.createElement('b');
    bold.textContent = money(value);
    box.append(small, bold);
    return box;
  }

  function ledgerRow(name, capital, gain, isSum = false) {
    const row = document.createElement('article');
    row.className = 'ledger-row' + (isSum ? ' is-sum' : '');
    const title = document.createElement('h3');
    title.className = 'ln';
    title.textContent = name;
    row.append(title, cell('c', 'Capital', capital), cell('g', 'Ganancia', gain), cell('t', 'Total', number(capital) + number(gain)));
    return row;
  }

  function check(list, kind, text) {
    const item = document.createElement('li');
    item.className = kind;
    const mark = document.createElement('b');
    mark.className = 'mark';
    mark.textContent = kind === 'ok' ? '✓' : kind === 'warn' ? '!' : 'i';
    const span = document.createElement('span');
    span.textContent = text;
    item.append(mark, span);
    list.append(item);
  }

  function compareBanks(banks) {
    const rows = $('#bankRows');
    rows.replaceChildren();
    $('#bankReview').hidden = !banks.length;
    let expected = 0;
    const entries = banks.map(bank => {
      const cents = Fondos.centavos(bank.capital) + Fondos.centavos(bank.ganancia);
      expected += cents;
      const row = document.createElement('div');
      row.className = 'bank-line';
      const name = document.createElement('span');
      name.textContent = bank.nombre;
      const amount = document.createElement('strong');
      amount.textContent = money(cents / 100);
      const input = document.createElement('input');
      input.type = 'number';
      input.step = '0.01';
      input.inputMode = 'decimal';
      input.placeholder = 'Q 0.00';
      input.autocomplete = 'off';
      input.setAttribute('aria-label', 'Saldo real de ' + bank.nombre);
      const note = document.createElement('small');
      row.append(name, amount, input, note);
      rows.append(row);
      input.addEventListener('input', update);
      return {input, cents, note};
    });
    function describe(delta) {
      return delta === 0 ? 'Cuadra' : (delta > 0 ? 'Sobran ' : 'Faltan ') + money(Math.abs(delta) / 100);
    }
    function update() {
      let actual = 0, count = 0, mismatches = 0;
      for (const {input, cents, note} of entries) {
        if (!input.validity.valid || input.value === '') {
          note.textContent = input.validity.valid ? '' : 'Revisa el importe y los centavos.';
          continue;
        }
        const value = Fondos.centavos(input.value);
        actual += value;
        count++;
        if (value !== cents) mismatches++;
        note.textContent = describe(value - cents);
        note.className = value === cents ? 'balanced' : '';
      }
      const complete = count === entries.length;
      $('#bankActual').textContent = complete ? money(actual / 100) : '—';
      $('#bankDifference').textContent = !complete ? 'Ingresa todos los saldos para comparar la suma.'
        : actual === expected && mismatches ? 'La suma cuadra, pero hay diferencias entre cuentas.'
        : 'Total · ' + describe(actual - expected);
    }
    $('#bankExpected').textContent = money(expected / 100);
    update();
  }

  function render(data) {
    if (data.mes) {
      $('#monthLabel').textContent = new Date(data.mes + '-01T12:00:00')
        .toLocaleDateString('es-GT', {month: 'long', year: 'numeric'});
    }

    const banks = Array.isArray(data.bancos) ? data.bancos : [];
    compareBanks(banks);
    const sumCapital = banks.reduce((sum, bank) => sum + number(bank.capital), 0);
    const sumGain = banks.reduce((sum, bank) => sum + number(bank.ganancia), 0);
    const totalCapital = number(data.capitalDepositosMasCaja ?? data.capital);
    const totalGain = number(data.gananciaDepositosMasCaja ?? data.personal);
    const pendingCapital = number(data.pendienteDepositoCapital);
    const pendingGain = number(data.pendienteDepositoGanancia);
    const fixedCashCapital = totalCapital - sumCapital - pendingCapital;
    const fixedCashGain = totalGain - sumGain - pendingGain;

    $('#goalCapital').textContent = money(totalCapital);
    $('#goalGain').textContent = money(totalGain);

    const ledger = $('#ledgerList');
    ledger.replaceChildren();
    if (!banks.length) {
      const empty = document.createElement('p');
      empty.className = 'empty-state';
      empty.textContent = 'Todavía no hay bancos registrados.';
      ledger.append(empty);
    } else {
      banks.forEach(bank => ledger.append(ledgerRow(bank.nombre, bank.capital, bank.ganancia)));
    }
    ledger.append(
      ledgerRow('Suma de bancos', sumCapital, sumGain, true),
      ledgerRow('En caja (fijo)', fixedCashCapital, fixedCashGain),
      ledgerRow('Cierres sin depositar', pendingCapital, pendingGain),
      ledgerRow('Total esperado', totalCapital, totalGain, true)
    );

    const checks = $('#checkList');
    checks.replaceChildren();
    if (banks.length) {
      check(checks, 'info', 'Suma de bancos: ' + money(sumCapital + sumGain) + '. Compárala con los saldos de Banrural y BAM.');
    } else {
      check(checks, 'warn', 'No hay bancos registrados para comparar sus saldos.');
    }

    if (pendingCapital >= 0 && pendingGain >= 0 && (pendingCapital > centTolerance || pendingGain > centTolerance)) {
      check(checks, 'warn', money(pendingCapital + pendingGain) + ' en cierres sin depositar (Capital ' + money(pendingCapital) + ' · Ganancia ' + money(pendingGain) + ').');
    } else if (pendingCapital < -centTolerance || pendingGain < -centTolerance) {
      check(checks, 'warn', 'Hay un saldo negativo en cierres pendientes. Revisa esos cierres antes de depositar.');
    } else {
      check(checks, 'ok', 'No hay cierres pendientes de depositar.');
    }

    const plan = Fondos.calcular(banks);
    if (!plan) {
      check(checks, 'warn', Fondos.resumen(plan, currency));
      return;
    }
    if (plan.compensado) check(checks, 'info', 'Compensación automática de ' + money(plan.compensado) +
      ' entre capital de BAM y ganancia de Banrural. Los saldos bancarios totales se conservan.');
    if (pendingCapital >= 0 && pendingGain > centTolerance) {
      const despues = Fondos.calcular(banks, [{ idBanco: plan.banrural, ganancia: pendingGain }]);
      const hoy = plan.fondo === 'Ganancia' ? 'Actualmente quedan ' + money(plan.monto) + ' de ganancia en Banrural. ' : '';
      check(checks, 'info', hoy + 'Después de depositar todo en Banrural · ' + Fondos.resumen(despues, currency) +
        (despues.adicional ? ' El depósito compensará otros ' + money(despues.adicional) + '.' : ''));
    } else {
      check(checks, plan.monto ? (plan.fondo === 'Capital' ? 'info' : 'warn') : 'ok', 'Con los saldos actuales · ' + Fondos.resumen(plan, currency));
    }
  }

  async function loadSummary() {
    message(pageMessage, 'Actualizando resumen…');
    try {
      const summary = await api('/api/finanzas/resumen?tendencias=true');
      render(summary);
      Metas.render(summary);
      message(pageMessage, 'Resumen actualizado.', true);
    } catch (error) {
      message(pageMessage, error.message);
    }
  }

  loginForm.addEventListener('submit', async event => {
    event.preventDefault();
    message(loginMessage, 'Validando acceso…');
    try {
      const result = await api('/api/productos/sesion', {
        method: 'POST',
        body: JSON.stringify({
          clave: new FormData(loginForm).get('clave'),
          pagina: 'dashboard.html'
        })
      });
      setSignedIn(true, result.nombre || 'Usuario');
      await loadSummary();
    } catch (error) {
      message(loginMessage, error.message);
      loginForm.querySelector('input').focus();
    }
  });

  $('#logoutButton').addEventListener('click', async () => {
    try { await api('/api/productos/sesion', {method: 'DELETE'}); } catch {}
    setSignedIn(false);
    message(loginMessage, '');
  });

  $('#refreshButton').addEventListener('click', loadSummary);

  async function initialize() {
    try {
      const status = await api('/api/productos/sesion');
      if (status.autenticado) {
        setSignedIn(true, status.nombre || 'Usuario');
        await loadSummary();
      } else {
        setSignedIn(false);
      }
    } catch (error) {
      setSignedIn(false);
      message(loginMessage, error.message);
    }
  }

  window.addEventListener('pageshow', e => { if(e.persisted && !dashboardApp.hidden) loadSummary(); });
  initialize();
})();