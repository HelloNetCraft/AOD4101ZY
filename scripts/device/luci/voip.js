'use strict';
'require view';
'require poll';
'require rpc';

function getLuciSessionHeader() {
	var sid = '';
	try {
		if (typeof rpc !== 'undefined' && typeof rpc.getSessionID === 'function')
			sid = rpc.getSessionID() || '';
	} catch (e) {}
	if (!sid && typeof L !== 'undefined' && L.env && L.env.sessionid)
		sid = L.env.sessionid;
	return sid;
}

function apiGet(path) {
	var headers = {};
	var sid = getLuciSessionHeader();
	if (sid) headers['Authorization'] = 'LuCI ' + sid;
	return fetch(path, {
		method: 'GET',
		credentials: 'same-origin',
		headers: headers
	}).then(function(r) {
		return r.text().then(function(txt) {
			var j;
			try { j = JSON.parse(txt); } catch (e) { j = { error: txt || r.statusText }; }
			if (!r.ok) throw new Error(j.error || ('HTTP ' + r.status));
			return j;
		});
	});
}

return view.extend({
	handleSaveApply: null,
	handleSave: null,
	handleReset: null,

	load: function() {
		return Promise.all([
			apiGet('/api/voip/status').catch(function(e) { return { ok: false, error: e.message }; }),
			apiGet('/api/voip/calls?limit=50').catch(function(e) { return { ok: false, calls: [] }; })
		]);
	},

	render: function(data) {
		var status = data[0] || {};
		var callsData = data[1] || {};
		var showSecrets = false;
		var secretsCache = null;

		var root = E('div', { class: 'cbi-map' }, [
			E('h2', {}, 'Local VoIP PBX (Asterisk PJSIP)')
		]);

		var banner = E('div', {
			class: 'alert-message',
			style: 'margin-bottom:12px;padding:10px 14px;border-left:4px solid #3b82f6;'
		}, [
			E('strong', {}, 'Hardware Voice Note: '),
			E('span', {}, status.cellular_voice_reason ||
				'Local LAN SIP/RTP calling (1001, 1002, 1003, 600 Echo, 601 Milliwatt) is active. Cellular PSTN voice is disabled on hardware lacking an audio codec / VoLTE path.')
		]);
		root.appendChild(banner);

		var summaryBox = E('div', { class: 'cbi-section', style: 'margin-bottom:14px;' });
		var extTable = E('table', { class: 'table' }, [
			E('tr', { class: 'tr table-titles' }, [
				E('th', { class: 'th' }, 'Extension'),
				E('th', { class: 'th' }, 'Label'),
				E('th', { class: 'th' }, 'Status'),
				E('th', { class: 'th' }, 'Registered Contact'),
				E('th', { class: 'th' }, 'SIP Password')
			])
		]);

		var statusHeader = E('div', { style: 'display:flex;flex-wrap:wrap;gap:12px;align-items:center;margin-bottom:10px;' });
		var srvBadge = E('span', { class: 'label' }, '');
		var revealBtn = E('button', {
			class: 'btn cbi-button cbi-button-action',
			click: function() {
				showSecrets = !showSecrets;
				if (showSecrets && !secretsCache) {
					apiGet('/api/voip/status?include_secrets=1').then(function(s) {
						secretsCache = s;
						renderStatus(s);
					});
				} else {
					renderStatus(secretsCache || status);
				}
			}
		}, 'Show SIP Passwords');

		statusHeader.appendChild(srvBadge);
		statusHeader.appendChild(revealBtn);
		summaryBox.appendChild(statusHeader);
		summaryBox.appendChild(extTable);
		root.appendChild(summaryBox);

		var callsBox = E('div', { class: 'cbi-section' }, [
			E('h3', {}, 'Recent Call History (CDR)'),
			E('div', { id: 'voip_calls_wrap' })
		]);
		root.appendChild(callsBox);

		function renderStatus(st) {
			while (extTable.children.length > 1) extTable.removeChild(extTable.lastChild);
			srvBadge.textContent = (st.running ? 'Asterisk RUNNING' : 'Asterisk STOPPED') +
				' | Server: ' + (st.server || '192.168.0.1') + ':' + (st.sip_port || 5060) +
				' (' + (st.transport || 'UDP/TCP') + ') | RTP: ' + (st.rtp_range || '10000-10100') +
				' | Test Codes: 600 (Echo), 601 (1kHz Tone)';
			srvBadge.style.background = st.running ? '#15803d' : '#b91c1c';
			srvBadge.style.color = '#fff';
			srvBadge.style.padding = '4px 10px';
			srvBadge.style.borderRadius = '4px';
			revealBtn.textContent = showSecrets ? 'Hide SIP Passwords' : 'Show SIP Passwords';

			var list = st.extensions || [];
			list.forEach(function(e) {
				var pwText = '••••••••••••';
				if (showSecrets && secretsCache && Array.isArray(secretsCache.extensions)) {
					var match = secretsCache.extensions.find(function(x) { return x.ext === e.ext; });
					if (match && match.password) pwText = match.password;
				}
				extTable.appendChild(E('tr', { class: 'tr' }, [
					E('td', { class: 'td' }, E('strong', {}, e.ext)),
					E('td', { class: 'td' }, e.label || ''),
					E('td', { class: 'td' }, E('span', {
						style: 'font-weight:600;color:' + (e.online ? '#16a34a' : '#64748b')
					}, e.online ? ('Online (' + (e.rtt_ms != null ? e.rtt_ms + ' ms' : 'Avail') + ')') : (e.status || 'Offline'))),
					E('td', { class: 'td' }, e.contact || '—'),
					E('td', { class: 'td', style: 'font-family:monospace;' }, pwText)
				]));
			});
		}

		function renderCalls(calls) {
			var wrap = callsBox.querySelector('#voip_calls_wrap');
			wrap.innerHTML = '';
			if (!calls || !calls.length) {
				wrap.appendChild(E('p', { style: 'opacity:0.75;' }, 'No SIP calls recorded yet since last boot.'));
				return;
			}
			var tbl = E('table', { class: 'table' }, [
				E('tr', { class: 'tr table-titles' }, [
					E('th', { class: 'th' }, 'Time'),
					E('th', { class: 'th' }, 'From'),
					E('th', { class: 'th' }, 'To'),
					E('th', { class: 'th' }, 'Disposition'),
					E('th', { class: 'th' }, 'Duration (s)')
				])
			]);
			calls.forEach(function(c) {
				tbl.appendChild(E('tr', { class: 'tr' }, [
					E('td', { class: 'td' }, c.start_ts || ''),
					E('td', { class: 'td' }, c.clid || c.src || ''),
					E('td', { class: 'td' }, c.dst || ''),
					E('td', { class: 'td' }, c.disposition || ''),
					E('td', { class: 'td' }, String(c.billsec || 0) + ' / ' + String(c.duration || 0))
				]));
			});
			wrap.appendChild(tbl);
		}

		renderStatus(status);
		renderCalls(callsData.calls || []);

		poll.add(function() {
			return Promise.all([
				apiGet('/api/voip/status' + (showSecrets ? '?include_secrets=1' : '')).catch(function() { return null; }),
				apiGet('/api/voip/calls?limit=50').catch(function() { return null; })
			]).then(function(res) {
				if (res[0]) {
					if (showSecrets) secretsCache = res[0];
					renderStatus(res[0]);
				}
				if (res[1]) renderCalls(res[1].calls || []);
			});
		}, 5);

		return root;
	}
});
