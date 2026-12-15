/* OmniStore OMS Frontend — Vanilla JS. Terhubung ke REST API Laravel. */
const API_BASE = localStorage.getItem('api_base') || 'http://localhost:8000/api';

const $ = (s, r = document) => r.querySelector(s);
const $$ = (s, r = document) => [...r.querySelectorAll(s)];
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const money = n => (n === null || n === undefined || n === '') ? '-' : Number(n).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const num = n => Number(n ?? 0).toLocaleString('en-US');

const state = { token: localStorage.getItem('token'), user: JSON.parse(localStorage.getItem('user') || 'null'), charts: {}, productOptions: [] };
// Tekan Enter = jalankan aksi. Pakai addEventListener (nilai balik handler diabaikan),
// BUKAN `el.onkeydown = e => cond && fn()` yang mengembalikan false -> preventDefault -> huruf tidak bisa diketik.
function onEnter(sel, fn) {
  $(sel).addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); fn(); } });
}
const isAdmin = () => state.user?.role === 'admin';

/* ---------- API helper ---------- */
async function api(path, { method = 'GET', body, params } = {}) {
  let url = API_BASE + path;
  if (params) {
    const qs = new URLSearchParams();
    Object.entries(params).forEach(([k, v]) => { if (v !== '' && v !== null && v !== undefined) qs.append(k, v); });
    if ([...qs].length) url += '?' + qs.toString();
  }
  const headers = { Accept: 'application/json' };
  if (body) headers['Content-Type'] = 'application/json';
  if (state.token) headers.Authorization = 'Bearer ' + state.token;
  let res;
  try {
    res = await fetch(url, { method, headers, body: body ? JSON.stringify(body) : undefined });
  } catch (e) {
    return { ok: false, status: 0, data: { message: 'Tidak bisa terhubung ke API (' + API_BASE + '). Pastikan Docker berjalan.' } };
  }
  let data = null;
  try { data = await res.json(); } catch (e) { data = { message: 'Respons bukan JSON (HTTP ' + res.status + ')' }; }
  if (res.status === 401 && state.token && path !== '/auth/login') { doLogout(true); }
  return { ok: res.ok, status: res.status, data };
}
function errText(r) {
  const d = r.data || {};
  let t = d.message || ('HTTP ' + r.status);
  if (d.errors) t += '\n' + Object.values(d.errors).flat().join('\n');
  if (d.error) t += '\n' + d.error;
  return t;
}
function toast(msg, type = 'ok') {
  const el = $('#toast');
  el.className = 'rounded-lg p-3 text-sm whitespace-pre-line ' + (type === 'ok' ? 'bg-green-50 text-green-800 border border-green-200' : 'bg-red-50 text-red-800 border border-red-200');
  el.textContent = msg;
  clearTimeout(toast.t);
  toast.t = setTimeout(() => el.classList.add('hidden'), 6000);
}

/* ---------- Auth ---------- */
$('#login-api').textContent = API_BASE;
$$('.quick').forEach(b => b.onclick = () => { $('#login-username').value = b.dataset.u; $('#login-password').value = b.dataset.p; });
$('#login-form').onsubmit = async e => {
  e.preventDefault();
  const err = $('#login-error'); err.classList.add('hidden');
  $('#login-btn').disabled = true;
  const r = await api('/auth/login', { method: 'POST', body: { username: $('#login-username').value.trim(), password: $('#login-password').value } });
  $('#login-btn').disabled = false;
  if (!r.ok) { err.textContent = errText(r); err.classList.remove('hidden'); return; }
  state.token = r.data.token; state.user = r.data.user;
  localStorage.setItem('token', state.token); localStorage.setItem('user', JSON.stringify(state.user));
  showApp();
};
async function doLogout(silent) {
  if (!silent && state.token) await api('/auth/logout', { method: 'POST' });
  state.token = null; state.user = null;
  localStorage.removeItem('token'); localStorage.removeItem('user');
  $('#view-app').classList.add('hidden'); $('#view-login').classList.remove('hidden');
  if (silent) { $('#login-error').textContent = 'Sesi berakhir, silakan login kembali.'; $('#login-error').classList.remove('hidden'); }
}
$('#logout-btn').onclick = () => doLogout(false);

function showApp() {
  $('#view-login').classList.add('hidden'); $('#view-app').classList.remove('hidden');
  $('#who-name').textContent = state.user.username; $('#who-role').textContent = state.user.role;
  $$('.admin-only').forEach(el => el.classList.toggle('hidden', !isAdmin()));
  $('#checkout-note').classList.toggle('hidden', ['admin', 'operator'].includes(state.user.role));
  goPage('products');
}

/* ---------- Navigasi ---------- */
const loaders = {};
function goPage(p) {
  $$('.page').forEach(el => el.classList.add('hidden'));
  $('#page-' + p).classList.remove('hidden');
  $$('.nav-btn').forEach(b => b.classList.toggle('active', b.dataset.page === p));
  loaders[p] && loaders[p]();
}
$$('.nav-btn').forEach(b => b.onclick = () => goPage(b.dataset.page));

/* ---------- Pager generik ---------- */
function renderPager(el, d, onPage) {
  el.innerHTML = `<span>Halaman <b>${d.current_page}</b> dari <b>${d.last_page}</b> &middot; Total <b>${num(d.total)}</b> data</span>
    <span class="flex gap-2"><button class="btn btn-g" data-n="prev" ${d.current_page <= 1 ? 'disabled' : ''}>&laquo; Sebelumnya</button>
    <button class="btn btn-g" data-n="next" ${d.current_page >= d.last_page ? 'disabled' : ''}>Berikutnya &raquo;</button></span>`;
  el.querySelector('[data-n=prev]').onclick = () => onPage(d.current_page - 1);
  el.querySelector('[data-n=next]').onclick = () => onPage(d.current_page + 1);
}
function setTable(el, headers, rows) {
  el.innerHTML = '<thead><tr>' + headers.map(h => `<th>${h}</th>`).join('') + '</tr></thead><tbody>' +
    (rows.length ? rows.join('') : `<tr><td colspan="${headers.length}" class="text-center text-slate-400 py-6">Tidak ada data</td></tr>`) + '</tbody>';
}

/* ---------- Modal generik ---------- */
function openModal(title, fields, values, onSave) {
  $('#modal-title').textContent = title;
  $('#modal-error').classList.add('hidden');
  $('#modal-fields').innerHTML = fields.map(f => {
    const v = values[f.name] ?? '';
    const dis = f.readonly ? 'disabled' : '';
    const input = f.options
      ? `<select name="${f.name}" class="inp mt-1" ${dis}>${f.options.map(o => `<option ${o === v ? 'selected' : ''}>${esc(o)}</option>`).join('')}</select>`
      : `<input name="${f.name}" type="${f.type || 'text'}" ${f.step ? `step="${f.step}"` : ''} value="${esc(v)}" class="inp mt-1" ${f.required ? 'required' : ''} ${dis} ${f.max ? `maxlength="${f.max}"` : ''}>`;
    return `<div><label class="text-sm font-medium">${f.label}${f.required ? ' *' : ''}</label>${input}${f.hint ? `<p class="text-xs text-slate-400">${f.hint}</p>` : ''}</div>`;
  }).join('');
  $('#modal').classList.remove('hidden');
  $('#modal-form').onsubmit = async e => {
    e.preventDefault();
    const payload = {};
    fields.forEach(f => {
      if (f.readonly) return;
      const raw = $(`[name=${f.name}]`, $('#modal-form')).value;
      if (raw === '' && !f.required) { if (f.sendNull) payload[f.name] = null; return; }
      payload[f.name] = f.type === 'number' ? Number(raw) : raw;
    });
    $('#modal-save').disabled = true;
    const r = await onSave(payload);
    $('#modal-save').disabled = false;
    if (r.ok) { closeModal(); toast(r.data.message || 'Berhasil'); }
    else { $('#modal-error').textContent = errText(r); $('#modal-error').classList.remove('hidden'); }
    return r.ok;
  };
}
function closeModal() { $('#modal').classList.add('hidden'); }
$('#modal-cancel').onclick = closeModal;

/* ============ PRODUK ============ */
const PS = { page: 1 };
loaders.products = () => loadProducts(1);
async function loadProducts(page) {
  PS.page = page;
  const r = await api('/products', { params: { page, limit: 15, search: $('#products-search').value.trim(), category: $('#products-category').value.trim() } });
  if (!r.ok) return toast(errText(r), 'err');
  const showCost = state.user.role !== 'operator';
  const heads = ['ID', 'Nama', 'Kategori', 'Brand', 'Harga', ...(showCost ? ['Biaya (cost)'] : []), 'Stok', 'Rating', ...(isAdmin() ? ['Aksi'] : [])];
  setTable($('#products-table'), heads, r.data.data.map(p => `<tr><td>${esc(p.product_id)}</td><td class="max-w-xs truncate" title="${esc(p.product_name)}">${esc(p.product_name)}</td><td>${esc(p.product_category)}</td><td>${esc(p.brand)}</td><td>${money(p.unit_price)}</td>${showCost ? `<td>${money(p.product_cost)}</td>` : ''}<td>${num(p.stock)}</td><td>${p.product_rating ?? '-'}</td>${isAdmin() ? `<td class="space-x-1"><button class="btn btn-g" data-edit="${esc(p.product_id)}">Ubah</button><button class="btn btn-r" data-del="${esc(p.product_id)}">Hapus</button></td>` : ''}</tr>`));
  renderPager($('#products-pager'), r.data, loadProducts);
  const byId = Object.fromEntries(r.data.data.map(p => [p.product_id, p]));
  $$('#products-table [data-edit]').forEach(b => b.onclick = () => productModal(byId[b.dataset.edit]));
  $$('#products-table [data-del]').forEach(b => b.onclick = () => delItem('/products/' + b.dataset.del, b.dataset.del, () => loadProducts(PS.page)));
}
const productFields = isNew => [
  { name: 'product_id', label: 'Product ID', required: true, readonly: !isNew, max: 15, hint: isNew ? 'Contoh: PROD-999001' : '' },
  { name: 'product_name', label: 'Nama Produk', required: true },
  { name: 'product_category', label: 'Kategori', required: true },
  { name: 'product_subcategory', label: 'Subkategori', required: true },
  { name: 'brand', label: 'Brand', required: true },
  { name: 'supplier', label: 'Supplier', required: true },
  { name: 'unit_price', label: 'Harga Jual', type: 'number', step: '0.01', required: true },
  { name: 'product_cost', label: 'Biaya Produk', type: 'number', step: '0.01', required: true },
  { name: 'stock', label: 'Stok', type: 'number', step: '1' },
  { name: 'product_rating', label: 'Rating (0-5)', type: 'number', step: '0.1' },
];
function productModal(p) {
  const isNew = !p;
  openModal(isNew ? 'Tambah Produk' : 'Ubah Produk ' + p.product_id, productFields(isNew), p || {}, async payload => {
    let r;
    if (isNew) r = await api('/products', { method: 'POST', body: payload });
    else { delete payload.product_id; r = await api('/products/' + p.product_id, { method: 'PUT', body: payload }); }
    if (r.ok) loadProducts(PS.page);
    return r;
  });
}
$('#products-go').onclick = () => loadProducts(1);
onEnter('#products-search', () => loadProducts(1));
$('#products-add').onclick = () => productModal(null);

async function delItem(path, label, reload) {
  if (!confirm('Hapus ' + label + '? Tindakan ini tidak dapat dibatalkan.')) return;
  const r = await api(path, { method: 'DELETE' });
  toast(r.ok ? (r.data.message || 'Terhapus') : errText(r), r.ok ? 'ok' : 'err');
  if (r.ok) reload();
}

/* ============ PELANGGAN ============ */
const CS = { page: 1 };
loaders.customers = () => loadCustomers(1);
async function loadCustomers(page) {
  CS.page = page;
  const r = await api('/customers', { params: { page, limit: 15, search: $('#customers-search').value.trim(), segment: $('#customers-segment').value } });
  if (!r.ok) return toast(errText(r), 'err');
  const heads = ['ID', 'Nama', 'Usia', 'Segmen', 'Kota', 'Negara', 'Telepon', ...(isAdmin() ? ['CAC', 'Aksi'] : [])];
  setTable($('#customers-table'), heads, r.data.data.map(c => `<tr><td>${esc(c.customer_id)}</td><td>${esc(c.customer_name)}</td><td>${c.customer_age}</td><td>${esc(c.customer_segment)}</td><td>${esc(c.customer_city)}</td><td>${esc(c.customer_country)}</td><td>${c.phone ? esc(c.phone) : '<span class="text-slate-400">-</span>'}</td>${isAdmin() ? `<td>${money(c.customer_acquisition_cost)}</td><td class="space-x-1"><button class="btn btn-g" data-edit="${esc(c.customer_id)}">Ubah</button><button class="btn btn-r" data-del="${esc(c.customer_id)}">Hapus</button></td>` : ''}</tr>`));
  renderPager($('#customers-pager'), r.data, loadCustomers);
  const byId = Object.fromEntries(r.data.data.map(c => [c.customer_id, c]));
  $$('#customers-table [data-edit]').forEach(b => b.onclick = () => customerModal(byId[b.dataset.edit]));
  $$('#customers-table [data-del]').forEach(b => b.onclick = () => delItem('/customers/' + b.dataset.del, b.dataset.del, () => loadCustomers(CS.page)));
}
const customerFields = isNew => [
  { name: 'customer_id', label: 'Customer ID', required: true, readonly: !isNew, max: 15, hint: isNew ? 'Contoh: CUST-999001' : '' },
  { name: 'customer_name', label: 'Nama', required: true },
  { name: 'customer_age', label: 'Usia', type: 'number', required: true },
  { name: 'gender', label: 'Gender', options: ['Male', 'Female'], required: true },
  { name: 'customer_segment', label: 'Segmen', options: ['Consumer', 'Premium', 'VIP', 'Business'], required: true },
  { name: 'customer_city', label: 'Kota', required: true },
  { name: 'customer_state', label: 'Provinsi/State', required: true },
  { name: 'customer_country', label: 'Negara', required: true },
  { name: 'region', label: 'Region', required: true },
  { name: 'customer_postal_code', label: 'Kode Pos', required: true },
  { name: 'customer_acquisition_cost', label: 'Customer Acquisition Cost', type: 'number', step: '0.01', required: true },
  { name: 'phone', label: 'Telepon (dienkripsi AES)', hint: 'Disimpan terenkripsi di phone_encrypted', max: 30, sendNull: true },
];
function customerModal(c) {
  const isNew = !c;
  openModal(isNew ? 'Tambah Pelanggan' : 'Ubah Pelanggan ' + c.customer_id, customerFields(isNew), c || {}, async payload => {
    let r;
    if (isNew) r = await api('/customers', { method: 'POST', body: payload });
    else { delete payload.customer_id; r = await api('/customers/' + c.customer_id, { method: 'PUT', body: payload }); }
    if (r.ok) loadCustomers(CS.page);
    return r;
  });
}
$('#customers-go').onclick = () => loadCustomers(1);
onEnter('#customers-search', () => loadCustomers(1));
$('#customers-add').onclick = () => customerModal(null);

/* ============ PESANAN ============ */
loaders.orders = () => loadOrders(1);
async function loadOrders(page) {
  const r = await api('/orders', { params: { page, limit: 20, search: $('#orders-search').value.trim(), status: $('#orders-status').value, channel: $('#orders-channel').value } });
  if (!r.ok) return toast(errText(r), 'err');
  // Paginator Laravel dari DB::table()->paginate() menghitung total via COUNT(*)
  setTable($('#orders-table'), ['Order ID', 'Customer', 'Tanggal', 'Jam', 'Status', 'Kanal', 'Pembayaran', 'Gudang', 'Total'],
    r.data.data.map(o => `<tr><td>${esc(o.order_id)}</td><td>${esc(o.customer_id)}</td><td>${esc(o.order_date)}</td><td>${esc(o.order_time)}</td><td>${esc(o.order_status)}</td><td>${esc(o.sales_channel)}</td><td>${esc(o.payment_method)}</td><td>${esc(o.warehouse)}</td><td>${money(o.total_amount)} ${esc(o.currency)}</td></tr>`));
  renderPager($('#orders-pager'), r.data, loadOrders);
}
$('#orders-go').onclick = () => loadOrders(1);
onEnter('#orders-search', () => loadOrders(1));

/* ============ CHECKOUT ============ */
$('#co-warehouse').innerHTML = Array.from({ length: 15 }, (_, i) => `<option>WH-${String(i + 1).padStart(3, '0')}</option>`).join('');
loaders.checkout = async () => {
  const r = await api('/products', { params: { limit: 100 } });
  if (r.ok) state.productOptions = r.data.data;
  if (!$('#co-items').children.length) addItemRow();
  else refreshItemSelects();
};
function productOptionsHtml() {
  return state.productOptions.map(p => `<option value="${esc(p.product_id)}">${esc(p.product_id)} — ${esc(p.product_name.slice(0, 50))} (stok ${p.stock})</option>`).join('');
}
function addItemRow() {
  const row = document.createElement('div');
  row.className = 'flex gap-2 items-center co-row';
  row.innerHTML = `<select class="inp flex-1 co-prod">${productOptionsHtml()}</select><input type="number" min="1" value="1" class="inp w-28 co-qty"><button type="button" class="btn btn-r co-rm">&times;</button>`;
  row.querySelector('.co-rm').onclick = () => { if ($$('.co-row').length > 1) row.remove(); };
  $('#co-items').appendChild(row);
}
function refreshItemSelects() { $$('.co-prod').forEach(s => { const v = s.value; s.innerHTML = productOptionsHtml(); s.value = v; }); }
$('#co-add-item').onclick = addItemRow;
let custTimer;
$('#co-customer').oninput = () => {
  clearTimeout(custTimer);
  custTimer = setTimeout(async () => {
    const q = $('#co-customer').value.trim();
    if (q.length < 2) return;
    const r = await api('/customers', { params: { search: q, limit: 15 } });
    if (r.ok) $('#co-customers').innerHTML = r.data.data.map(c => `<option value="${esc(c.customer_id)}">${esc(c.customer_name)} (${esc(c.customer_city)})</option>`).join('');
  }, 300);
};
$('#checkout-form').onsubmit = async e => {
  e.preventDefault();
  const box = $('#checkout-result');
  const items = $$('.co-row').map(r => ({ product_id: $('.co-prod', r).value, quantity: parseInt($('.co-qty', r).value, 10) }));
  const body = {
    customer_id: $('#co-customer').value.trim(), sales_channel: $('#co-channel').value, payment_method: $('#co-payment').value,
    warehouse: $('#co-warehouse').value, shipping_method: $('#co-shipping').value, currency: ($('#co-currency').value.trim() || 'USD').toUpperCase(), items,
  };
  $('#co-submit').disabled = true;
  const r = await api('/orders/checkout', { method: 'POST', body });
  $('#co-submit').disabled = false;
  box.classList.remove('hidden');
  if (r.ok) {
    const o = r.data.order;
    box.className = 'bg-green-50 border border-green-200 text-green-800 rounded-lg p-3 text-sm';
    box.innerHTML = `<b>${esc(r.data.message)}</b><br>ID Pesanan: <b class="text-base">${esc(o.order_id)}</b> &middot; Status: ${esc(o.order_status)} &middot; Total: <b>${money(o.total_amount)} ${esc(o.currency)}</b>
      <ul class="list-disc ml-5 mt-1">${(o.items || []).map(i => `<li>${esc(i.product_id)} &times; ${i.quantity} &mdash; net ${money(i.net_sales)}</li>`).join('')}</ul>`;
    loaders.checkout();
  } else if (r.status === 400 && r.data.message === 'Insufficient stock') {
    box.className = 'bg-red-50 border border-red-200 text-red-800 rounded-lg p-3 text-sm';
    box.innerHTML = `<b>Stok tidak mencukupi (HTTP 400) &mdash; transaksi dibatalkan (rollback).</b><br>Produk <b>${esc(r.data.product_id)}</b>: stok tersedia <b>${r.data.available_stock}</b>, diminta <b>${r.data.requested_quantity}</b>.`;
  } else {
    box.className = 'bg-red-50 border border-red-200 text-red-800 rounded-lg p-3 text-sm whitespace-pre-line';
    box.textContent = 'Checkout gagal (HTTP ' + r.status + '): ' + errText(r);
  }
};

/* ============ LAPORAN ============ */
loaders.reports = () => { loadReport(); loadAudit(1); };
$('#reports-reload').onclick = loaders.reports;
function destroyChart(k) { if (state.charts[k]) { state.charts[k].destroy(); delete state.charts[k]; } }
async function loadReport() {
  const msg = $('#reports-msg'), body = $('#reports-body');
  const r = await api('/reports/summary');
  if (!r.ok) {
    body.classList.add('hidden'); msg.classList.remove('hidden');
    msg.textContent = r.status === 403 ? `Laporan hanya untuk role admin & manager. Role Anda (${state.user.role}) ditolak backend (HTTP 403).` : errText(r);
    return;
  }
  msg.classList.add('hidden'); body.classList.remove('hidden');
  const { monthly_sales: ms, top_products: tp, channel_breakdown: cb } = r.data;
  const sum = (a, k) => a.reduce((s, x) => s + Number(x[k] || 0), 0);
  const rev = sum(ms, 'total_revenue'), prof = sum(ms, 'total_profit'), ord = sum(ms, 'total_orders');
  $('#report-cards').innerHTML = [['Total Omzet', money(rev), 'indigo'], ['Total Profit', money(prof), 'green'], ['Total Pesanan', num(ord), 'amber'], ['Margin', rev ? (prof / rev * 100).toFixed(1) + '%' : '-', 'sky']]
    .map(([t, v, c]) => `<div class="rounded-xl p-4 bg-${c}-50 border border-${c}-200"><div class="text-xs text-slate-500">${t}</div><div class="text-xl font-bold text-${c}-700">${v}</div></div>`).join('');
  destroyChart('m'); destroyChart('c');
  state.charts.m = new Chart($('#chart-monthly'), {
    type: 'bar', data: { labels: ms.map(m => m.month), datasets: [
      { label: 'Omzet', data: ms.map(m => Number(m.total_revenue)), backgroundColor: '#6366f1' },
      { label: 'Profit', data: ms.map(m => Number(m.total_profit)), backgroundColor: '#22c55e' }] },
    options: { responsive: true, plugins: { title: { display: true, text: 'Omzet & Profit Bulanan' } } },
  });
  state.charts.c = new Chart($('#chart-channel'), {
    type: 'doughnut', data: { labels: cb.map(c => c.sales_channel), datasets: [{ data: cb.map(c => Number(c.total_revenue)), backgroundColor: ['#6366f1', '#22c55e', '#f59e0b', '#0ea5e9', '#ec4899'] }] },
    options: { plugins: { title: { display: true, text: 'Omzet per Sales Channel' } } },
  });
  setTable($('#top-table'), ['#', 'Produk', 'Kategori', 'Brand', 'Unit', 'Omzet', 'Profit'],
    tp.map((p, i) => `<tr><td>${i + 1}</td><td class="max-w-xs truncate" title="${esc(p.product_name)}">${esc(p.product_id)} ${esc(p.product_name)}</td><td>${esc(p.product_category)}</td><td>${esc(p.brand)}</td><td>${num(p.total_units_sold)}</td><td>${money(p.total_revenue)}</td><td>${money(p.total_profit)}</td></tr>`));
  setTable($('#channel-table'), ['Channel', 'Pesanan', 'Unit', 'Omzet', 'Profit'],
    cb.map(c => `<tr><td>${esc(c.sales_channel)}</td><td>${num(c.total_orders)}</td><td>${num(c.total_units_sold)}</td><td>${money(c.total_revenue)}</td><td>${money(c.total_profit)}</td></tr>`));
}
async function loadAudit(page) {
  const msg = $('#audit-msg'), body = $('#audit-body');
  if (!isAdmin()) {
    body.classList.add('hidden'); msg.classList.remove('hidden');
    msg.textContent = `Log audit hanya dapat dilihat oleh role admin. Anda login sebagai ${state.user.role}.`;
    return;
  }
  const r = await api('/security/audit-logs', { params: { page, limit: 10 } });
  if (!r.ok) { body.classList.add('hidden'); msg.classList.remove('hidden'); msg.textContent = errText(r); return; }
  msg.classList.add('hidden'); body.classList.remove('hidden');
  const js = v => v == null ? '-' : esc(JSON.stringify(v));
  setTable($('#audit-table'), ['ID', 'Tabel', 'Aksi', 'Record', 'Oleh', 'Data Lama', 'Data Baru', 'Waktu'],
    r.data.data.map(l => `<tr><td>${l.log_id}</td><td>${esc(l.table_name)}</td><td>${esc(l.action_type)}</td><td>${esc(l.record_id)}</td><td>${esc(l.changed_by)}</td><td class="max-w-[14rem] truncate font-mono text-xs" title='${js(l.old_data)}'>${js(l.old_data)}</td><td class="max-w-[14rem] truncate font-mono text-xs" title='${js(l.new_data)}'>${js(l.new_data)}</td><td>${esc(l.changed_at)}</td></tr>`));
  renderPager($('#audit-pager'), r.data, loadAudit);
}

/* ---------- Demo SQL Injection ---------- */
$$('.sqli-ex').forEach(b => b.onclick = () => { $('#sqli-q').value = b.dataset.q; runSqli(); });
$('#sqli-run').onclick = runSqli;
onEnter('#sqli-q', runSqli);
function sqliHtml(r, key) {
  if (!r.ok) return `<div class="text-red-700 bg-red-50 rounded p-2 text-xs whitespace-pre-line">HTTP ${r.status}: ${esc(errText(r)).slice(0, 600)}</div>`;
  const d = r.data;
  return `<div class="text-xs mb-1">Jumlah baris dikembalikan: <b class="text-base ${key === 'vuln' && d.count > 0 ? 'text-red-600' : ''}">${d.count}</b></div>
    <div class="text-xs mb-1 text-slate-500">${key === 'vuln' ? 'Query yang dieksekusi:' : 'Input terparameter:'}</div>
    <pre class="code">${esc(key === 'vuln' ? d.executed_query : d.parameterized_input)}</pre>
    <div class="text-xs mt-2 mb-1 text-slate-500">Data (maks 10 baris ditampilkan):</div>
    <pre class="code">${esc(JSON.stringify(d.data.slice(0, 10), null, 1))}</pre>`;
}
async function runSqli() {
  const q = $('#sqli-q').value;
  $('#sqli-vuln').textContent = 'Memuat...'; $('#sqli-sec').textContent = 'Memuat...';
  const [v, s] = await Promise.all([api('/demo/sqli-vulnerable', { params: { q } }), api('/demo/sqli-secure', { params: { q } })]);
  $('#sqli-vuln').innerHTML = sqliHtml(v, 'vuln');
  $('#sqli-sec').innerHTML = sqliHtml(s, 'sec');
}

/* ---------- Init ---------- */
if (state.token && state.user) showApp(); else $('#view-login').classList.remove('hidden');
