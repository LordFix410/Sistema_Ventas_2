window.Metas = (() => {
  const $ = id => document.getElementById(id);
  const gt = new Intl.NumberFormat('es-GT', { style:'currency',currency:'GTQ' });
  const money = cents => gt.format(cents / 100);
  const cents = n => Math.round(Number(n || 0)*100);
  const iso = d => d.toISOString().slice(0,10);
  const date = key => new Date(key+'T12:00:00Z');
  const shift = (day,n) => iso(new Date(date(day).getTime()+n*86400000));
  const sum = (items,key) => items.reduce((s,x)=>s+x[key],0);
  const tag = (name,text,style) => {
    const el=document.createElement(name);
    if(text!=null)el.textContent=text;
    if(style)el.className=style;
    return el;
  };
  function line(parent,title,value,hint='',style=''){
    const row=tag('div',null,'month-value'), left=tag('span',title);
    if(hint)left.append(tag('small',hint));
    row.append(left,tag('b',value,style));
    parent.append(row);
  }
  function bars(parent,rows){
    parent.replaceChildren();
    const max=Math.max(1,...rows.map(x=>Math.abs(x.value)));
    for(const {label,value} of rows){
      const row=tag('div',null,'month-bar'),track=tag('i'),fill=tag('span');
      fill.style.width=(100*Math.abs(value)/max)+'%';
      if(value<0)fill.className='negative';
      track.append(fill);
      row.append(tag('span',label),track,tag('b',money(value)));
      parent.append(row);
    }
  }
  function model(data, floor){
    const today=data.fecha, first=data.mes+'-01', now=date(today);
    const length=new Date(Date.UTC(now.getUTCFullYear(),now.getUTCMonth()+1,0)).getUTCDate();
    const days=new Map(data.dias.map(x=>[x.fecha,{ventas:cents(x.ventas),capital:cents(x.capital),ganancia:cents(x.ganancia)}]));
    const elapsed=now.getUTCDate()-(days.has(today)?0:1), left=length-elapsed;
    const months=Array.from({length:6},(_,i)=>{
      const d=date(first);
      d.setUTCMonth(d.getUTCMonth()+i-5);
      const key=iso(d).slice(0,7);
      const entries=[...days].filter(([day])=>day.startsWith(key)).map(([,item])=>item);
      const ganancia=sum(entries,'ganancia'), gastos=cents(data.egresos[key]);
      return {key,ventas:sum(entries,'ventas'),capital:sum(entries,'capital'),ganancia,gastos,neto:ganancia-gastos,closes:entries.length};
    });
    const month=months[5];
    const bills=data.cuotas.map(x=>{
      const cost=cents(x.monto), paid=cents(x.pagado);
      return {...x,cost,paid,balance:Math.max(0,cost-paid),extra:Math.max(0,paid-cost)};
    });
    const program=sum(bills,'cost'),remaining=sum(bills,'balance'),extra=sum(bills,'extra');
    const goal=Math.max(floor,program),missing=Math.max(0,goal-month.ganancia);
    const projection=elapsed && month.closes ? Math.round(month.ganancia*length/elapsed) : null;
    return {today,days,months,month,bills,program,remaining,extra,goal,missing,projection,left,length,elapsed};
  }
  function render(data){
    const key='metaMinimaGTQ';
    try { $('floor').value=localStorage.getItem(key)||''; } catch {}
    function draw(){
      const floor=Math.max(0,cents($('floor').value));
      const m=model(data,floor);
      const {today,days,months,month,bills,program,remaining,extra,goal,missing,projection,left,length,elapsed}=m;
      const pct=goal?100*month.ganancia/goal:0;
      $('ring').style.setProperty('--pct',Math.min(100,pct)+'%');
      $('ratio').textContent=goal?(pct>999?'999+':Math.floor(pct))+'%':'—';
      $('earned').textContent=money(month.ganancia);
      $('target').textContent=goal?'de '+money(goal):'Configura tu primera cuota';
      $('remaining').textContent=!goal?'Sin meta definida':missing?'Faltan '+money(missing):'Meta alcanzada';
      $('needSales').textContent=!goal||!left?'—':money(Math.ceil(missing*100/(39*left)));
      $('needGain').textContent=!goal||!left?'—':money(Math.ceil(missing/left));
      $('pace').textContent=left?left+' días disponibles'+(days.has(today)?' a partir de mañana.':' contando hoy.'):'Mes completado.';
      const delta=projection===null?null:projection-goal;
      $('forecast').className=delta===null||!goal?'':delta>=0?'good':delta>=-goal*.1?'soon':'late';
      $('forecast').textContent=delta===null?'Aún no hay cierres del mes':!goal?'Ganancia estimada '+money(projection):
        delta>=0?money(delta)+' por encima de la meta':'Faltarían '+money(-delta);
      const list=$('projection');
      list.replaceChildren();
      if(projection!==null){
        line(list,'Ventas estimadas',money(Math.round(month.ventas*length/elapsed)));
        line(list,'Capital estimado',money(Math.round(month.capital*length/elapsed)));
        line(list,'Ganancia estimada',money(projection));
      }
      line(list,'Ganancia menos salidas del mes',money(month.neto),'Ya salieron '+money(month.gastos)+' de Ganancia');
      $('basis').textContent='Estimación por promedio diario · '+month.closes+' días con cierre de '+elapsed+' transcurridos. La ganancia asignada no mide la utilidad real por producto.';
      $('payments').textContent=money(program-remaining)+' cubiertos de '+money(program)+' · '+money(remaining)+' pendientes';
      $('coverage').value=program?100*(program-remaining)/program:0;
      const due=bills.filter(b=>b.balance&&b.vence&&b.vence<=shift(today,7));
      $('dueAlert').textContent=due.length?money(sum(due,'balance'))+' vencidos o por vencer en los próximos 7 días.':bills.length?'Sin vencimientos pendientes en los próximos 7 días.':'Agrega gastos fijos para calcular tu meta.';
      $('dueAlert').className=due.some(x=>x.vence<today)?'late':due.length?'soon':'good';
      $('billRows').replaceChildren();
      for(const b of bills){
        const late=b.balance&&b.vence&&b.vence<today;
        const label=b.extra?'Exceso '+money(b.extra):!b.balance?'Pagado':(late?'Vencido ':'Faltan ')+money(b.balance);
        line($('billRows'),b.nombre,label,'Pagado '+money(b.paid)+' de '+money(b.cost)+(b.vence?' · día '+b.vence.slice(-2):''),late?'late':b.balance||b.extra?'soon':'good');
      }
      $('excess').textContent=(extra?'Exceso sobre cuotas '+money(extra)+'. ':'')+'Los pagos en Otros no cubren automáticamente una cuota.';
      const fortnight=Array.from({length:14},(_,i)=>{
        const day=shift(today,i-13);
        return {label:date(day).toLocaleDateString('es-GT',{weekday:'short',day:'numeric',timeZone:'UTC'}),...(days.get(day)||{ventas:0,ganancia:0})};
      });
      const week=fortnight.slice(7), prev=sum(fortnight.slice(0,7),'ventas'), sales=sum(week,'ventas');
      const best=week.reduce((a,b)=>a.ventas>=b.ventas?a:b);
      bars($('weekBars'),week.map(x=>({...x,value:x.ventas})));
      $('weekStats').textContent='Promedio diario · '+money(sales/7)+' en ventas y '+money(sum(week,'ganancia')/7)+' en ganancia. '+
        (sales?'Mejor día '+best.label+'. ':'')+(prev?((sales-prev)*100/prev).toFixed(1)+' % frente a los 7 días previos.':'Sin ventas en los 7 días previos.');
      const trend=()=>bars($('trendBars'),months.map(x=>({label:date(x.key+'-01').toLocaleDateString('es-GT',{month:'short',year:'2-digit',timeZone:'UTC'}),value:x[$('metric').value]})));
      $('metric').onchange=trend;
      trend();
      $('topProducts').replaceChildren();
      for(const item of data.masVendidos||[])line($('topProducts'),item.nombre,item.cantidad+' uds.');
      if(!data.masVendidos?.length)$('topProducts').textContent='Sin datos disponibles.';
      $('monthly').hidden=false;
    }
    $('floor').onchange=()=>{
      if(!$('floor').reportValidity())return;
      try { localStorage.setItem(key,$('floor').value); } catch {}
      draw();
    };
    draw();
  }
  return {render,model};
})();
