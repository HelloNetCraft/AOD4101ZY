'use strict';
'require view';
'require ui';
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

function apiFetch(path, opts) {
	opts = opts || {};
	opts.credentials = 'same-origin';
	opts.headers = opts.headers || {};
	var sid = getLuciSessionHeader();
	if (sid && !opts.headers['Authorization'])
		opts.headers['Authorization'] = 'LuCI ' + sid;
	if (opts.body && !opts.headers['Content-Type'])
		opts.headers['Content-Type'] = 'application/json';
	return fetch('/api' + path, opts).then(function(r) {
		return r.json().then(function(d) {
			if (!r.ok) {
				var err = new Error((d && d.error) ? d.error : ('HTTP ' + r.status));
				err.data = d;
				throw err;
			}
			return d;
		});
	});
}

function isGsm7(str) {
	var gsm = "@£$¥èéùìòÇ\nØø\rÅåΔ_ΦΓΛΩΠΨΣΘΞÆæßÉ !\"#¤%&'()*+,-./0123456789:;<=>?¡ABCDEFGHIJKLMNOPQRSTUVWXYZÄÖÑÜ§¿abcdefghijklmnopqrstuvwxyzäöñüà^{}\\[~]|€";
	for (var i = 0; i < str.length; i++) {
		if (gsm.indexOf(str.charAt(i)) === -1) return false;
	}
	return true;
}

function measureSms(text) {
	if (!text) return '0 chars · 0 SMS';
	if (isGsm7(text)) {
		var ext = "^{}\\[~]|€", units = 0;
		for (var i = 0; i < text.length; i++)
			units += (ext.indexOf(text.charAt(i)) !== -1) ? 2 : 1;
		var parts = (units <= 160) ? 1 : Math.ceil(units / 153);
		return units + ' chars · ' + parts + ' SMS (GSM-7)';
	}
	var len = text.length;
	var uParts = (len <= 70) ? 1 : Math.ceil(len / 67);
	return len + ' chars · ' + uParts + ' SMS (Unicode UCS-2)';
}

function fmtTime(ts) {
	if (!ts) return '-';
	var d = new Date(ts * 1000);
	return d.toLocaleString();
}

function statusBadge(st) {
	var colors = {
		delivered: '#5cb85c',
		sent: '#5bc0de',
		queued: '#f0ad4e',
		failed: '#d9534f',
		received: '#777'
	};
	return E('span', {
		'style': 'display:inline-block; padding:2px 6px; border-radius:3px; font-size:11px; color:#fff; background:' + (colors[st] || '#666') + ';'
	}, st || '-');
}

return view.extend({
	load: function() {
		return Promise.all([
			apiFetch('/sms/status'),
			apiFetch('/sms/conversations'),
			apiFetch('/sms/messages?limit=200')
		]);
	},

	render: function(initial) {
		var st = initial[0] || {};
		var convData = initial[1] || {};
		var msgData = initial[2] || {};

		var state = {
			tab: 'conversations',
			selectedPeer: null,
			search: '',
			status: st,
			conversations: convData.conversations || [],
			messages: msgData.messages || [],
			lastUnread: (st.counts && st.counts.unread) ? st.counts.unread : 0,
			tokenVisible: false,
			tokenVal: ''
		};

		var statusEl = E('span', { 'style': 'font-size:13px;' });
		var notifyEl = E('div', { 'style': 'display:none; padding:10px 14px; margin-bottom:10px; border-radius:4px; background:#234e70; color:#fff; font-weight:bold;' });
		var unreadBadge = E('span', { 'style': 'margin-left:8px; padding:2px 8px; border-radius:10px; font-size:12px; font-weight:bold; background:#d9534f; color:#fff; display:none;' });
		var contentEl = E('div');
		var searchIn = E('input', {
			'type': 'text',
			'class': 'cbi-input-text',
			'placeholder': _('Search number or text...'),
			'style': 'width:220px;'
		});

		// Compose elements
		var composeBox = E('fieldset', { 'class': 'cbi-section', 'style': 'display:none;' });
		var toIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': '+910000000000', 'style': 'width:260px;' });
		var bodyIn = E('textarea', { 'class': 'cbi-input-textarea', 'rows': 3, 'style': 'width:100%; max-width:560px;', 'placeholder': _('Type SMS message (ASCII or Unicode)...') });
		var countEl = E('div', { 'style': 'font-size:12px; color:#888; margin-top:4px;' }, '0 chars · 0 SMS');
		var sendOut = E('div', { 'style': 'margin-top:8px; font-weight:bold;' });
		var sendBtn = E('button', { 'class': 'cbi-button cbi-button-apply' }, _('Send SMS'));

		bodyIn.addEventListener('input', function() {
			countEl.textContent = measureSms(bodyIn.value);
		});

		// Token panel
		var tokenBox = E('fieldset', { 'class': 'cbi-section', 'style': 'display:none;' });
		var tokenPre = E('code', { 'style': 'padding:4px 8px; background:#111; color:#0f0; border-radius:3px; user-select:all;' }, 'Loading...');

		function updateHeader() {
			var s = state.status || {};
			var c = s.counts || { total: 0, inbox: 0, sent: 0, unread: 0 };
			var modeTxt = s.ready
				? ('Modem Ready · SMSC: ' + (s.smsc || '-') + ' · SIM/ME: ' + (s.storage_used || 0) + '/' + (s.storage_total || 60))
				: ('Modem Waiting (' + (s.last_error || 'connecting') + ')');
			statusEl.style.color = s.ready ? '#5cb85c' : '#f0ad4e';
			statusEl.textContent = modeTxt + ' · DB: ' + c.total + ' msgs';
			if (c.unread > 0) {
				unreadBadge.style.display = 'inline-block';
				unreadBadge.textContent = c.unread + ' unread';
			} else {
				unreadBadge.style.display = 'none';
			}
		}

		function reloadAll(quiet) {
			return Promise.all([
				apiFetch('/sms/status'),
				apiFetch('/sms/conversations'),
				apiFetch('/sms/messages?limit=200' + (state.search ? ('&q=' + encodeURIComponent(state.search)) : ''))
			]).then(function(res) {
				var newSt = res[0] || {};
				var newUnread = (newSt.counts && newSt.counts.unread) ? newSt.counts.unread : 0;
				if (newUnread > state.lastUnread) {
					notifyEl.style.display = 'block';
					notifyEl.textContent = _('New incoming SMS received! (' + newUnread + ' unread)');
					if (window.Notification && Notification.permission === 'granted') {
						try { new Notification('Zyxel ODU SMS', { body: 'New incoming SMS received (' + newUnread + ' unread)' }); } catch (e) {}
					}
				}
				state.lastUnread = newUnread;
				state.status = newSt;
				state.conversations = (res[1] && res[1].conversations) ? res[1].conversations : [];
				state.messages = (res[2] && res[2].messages) ? res[2].messages : [];
				updateHeader();
				renderBody();
			}, function(err) {
				if (!quiet) {
					notifyEl.style.display = 'block';
					notifyEl.textContent = _('API error: ') + err.message;
				}
			});
		}

		function doSend(targetNum, textVal, outEl, btnEl, onDone) {
			var to = (targetNum || '').trim();
			var txt = textVal || '';
			if (!to || !txt) {
				outEl.style.color = '#d9534f';
				outEl.textContent = _('Recipient and message text are required.');
				return;
			}
			btnEl.disabled = true;
			outEl.style.color = '#5bc0de';
			outEl.textContent = _('Sending via SIM...');
			apiFetch('/sms/send', {
				method: 'POST',
				body: JSON.stringify({ to: to, text: txt })
			}).then(function(res) {
				btnEl.disabled = false;
				var m = res.message || {};
				outEl.style.color = '#5cb85c';
				outEl.textContent = _('SMS ') + (m.status || 'sent') + ' (ID ' + (m.id || '?') + ', ' + (m.parts_total || 1) + ' part(s), ' + (m.encoding || '') + ')';
				if (onDone) onDone();
				reloadAll(true);
			}, function(err) {
				btnEl.disabled = false;
				outEl.style.color = '#d9534f';
				outEl.textContent = _('Send failed: ') + err.message;
				reloadAll(true);
			});
		}

		sendBtn.addEventListener('click', function() {
			doSend(toIn.value, bodyIn.value, sendOut, sendBtn, function() {
				bodyIn.value = '';
				countEl.textContent = '0 chars · 0 SMS';
			});
		});

		composeBox.appendChild(E('legend', _('New SMS')));
		composeBox.appendChild(E('table', { 'class': 'table' }, [
			E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left', 'width': '25%' }, _('To Number')), E('td', { 'class': 'td left' }, toIn)]),
			E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left' }, _('Message')), E('td', { 'class': 'td left' }, [bodyIn, countEl])])
		]));
		composeBox.appendChild(E('div', { 'style': 'margin-top:8px;' }, [sendBtn, sendOut]));

		function openThread(peer) {
			state.tab = 'thread';
			state.selectedPeer = peer;
			apiFetch('/sms/conversations/' + encodeURIComponent(peer) + '/read', { method: 'POST' }).then(function() {
				reloadAll(true);
			}, function() {
				renderBody();
			});
		}

		function deleteMsg(id) {
			apiFetch('/sms/messages/' + id, { method: 'DELETE' }).then(function() {
				reloadAll(true);
			});
		}

		function filterList(list, keyFn) {
			var q = state.search.toLowerCase();
			if (!q) return list;
			return list.filter(function(item) { return keyFn(item).toLowerCase().indexOf(q) !== -1; });
		}

		function renderMsgTable(msgs) {
			if (!msgs.length) return E('div', { 'style': 'padding:16px; color:#888;' }, _('No messages found.'));
			var rows = [
				E('tr', { 'class': 'tr table-titles' }, [
					E('th', { 'class': 'th' }, _('Dir')),
					E('th', { 'class': 'th' }, _('Number')),
					E('th', { 'class': 'th' }, _('Message')),
					E('th', { 'class': 'th' }, _('Status')),
					E('th', { 'class': 'th' }, _('Time')),
					E('th', { 'class': 'th' }, _('Actions'))
				])
			];
			msgs.forEach(function(m) {
				var unreadDot = (m.direction === 'in' && !m.is_read) ? E('span', { 'style': 'display:inline-block; width:8px; height:8px; border-radius:50%; background:#d9534f; margin-right:6px;' }) : '';
				rows.push(E('tr', { 'class': 'tr', 'style': (m.direction === 'in' && !m.is_read) ? 'font-weight:bold;' : '' }, [
					E('td', { 'class': 'td' }, m.direction === 'in' ? 'IN' : 'OUT'),
					E('td', { 'class': 'td' }, E('a', { 'href': '#', 'click': function(ev) { ev.preventDefault(); openThread(m.peer); } }, m.peer)),
					E('td', { 'class': 'td', 'style': 'white-space:pre-wrap; max-width:440px; word-break:break-word;' }, [unreadDot, m.body]),
					E('td', { 'class': 'td' }, [statusBadge(m.status), m.parts_total > 1 ? (' (' + m.parts_total + 'p)') : '']),
					E('td', { 'class': 'td', 'style': 'font-size:12px;' }, fmtTime(m.timestamp)),
					E('td', { 'class': 'td' }, [
						E('button', {
							'class': 'cbi-button',
							'click': function() { openThread(m.peer); }
						}, _('Reply')),
						' ',
						E('button', {
							'class': 'cbi-button cbi-button-negative',
							'click': function() { deleteMsg(m.id); }
						}, _('Delete'))
					])
				]));
			});
			return E('table', { 'class': 'table' }, rows);
		}

		function renderBody() {
			while (contentEl.firstChild) contentEl.removeChild(contentEl.firstChild);

			if (state.tab === 'thread' && state.selectedPeer) {
				var peer = state.selectedPeer;
				var threadMsgs = state.messages.filter(function(m) { return m.peer === peer; }).slice().reverse();
				var replyIn = E('textarea', { 'class': 'cbi-input-textarea', 'rows': 2, 'style': 'width:100%; max-width:520px;', 'placeholder': _('Reply to ') + peer + '...' });
				var replyCount = E('div', { 'style': 'font-size:12px; color:#888;' }, '0 chars · 0 SMS');
				var replyOut = E('div', { 'style': 'margin-top:6px; font-weight:bold;' });
				var replyBtn = E('button', { 'class': 'cbi-button cbi-button-apply' }, _('Send Reply'));
				replyIn.addEventListener('input', function() { replyCount.textContent = measureSms(replyIn.value); });
				replyBtn.addEventListener('click', function() {
					doSend(peer, replyIn.value, replyOut, replyBtn, function() {
						replyIn.value = '';
						replyCount.textContent = '0 chars · 0 SMS';
					});
				});

				var bubbles = threadMsgs.length ? threadMsgs.map(function(m) {
					var isOut = (m.direction === 'out');
					return E('div', {
						'style': 'margin:8px 0; padding:10px 12px; border-radius:6px; max-width:640px; border:1px solid #444; background:' + (isOut ? 'rgba(91,192,222,0.14)' : 'rgba(255,255,255,0.06)') + ';'
					}, [
						E('div', { 'style': 'font-size:11px; color:#999; margin-bottom:4px; display:flex; justify-content:space-between;' }, [
							E('span', (isOut ? 'You -> ' : 'From ') + m.peer + ' · ' + fmtTime(m.timestamp)),
							E('span', [statusBadge(m.status), ' ', E('a', { 'href': '#', 'style': 'color:#d9534f; margin-left:6px;', 'click': function(ev) { ev.preventDefault(); deleteMsg(m.id); } }, _('Delete'))])
						]),
						E('div', { 'style': 'white-space:pre-wrap; word-break:break-word;' }, m.body)
					]);
				}) : [E('div', { 'style': 'padding:12px; color:#888;' }, _('No messages in thread.'))];

				contentEl.appendChild(E('div', [
					E('div', { 'style': 'margin-bottom:10px;' }, [
						E('button', { 'class': 'cbi-button', 'click': function() { state.tab = 'conversations'; state.selectedPeer = null; renderBody(); } }, _('<- Back to Conversations')),
						E('strong', { 'style': 'margin-left:12px;' }, _('Conversation with ') + peer)
					]),
					E('div', { 'style': 'max-height:380px; overflow:auto; padding:6px; border:1px solid #333; border-radius:4px; margin-bottom:10px;' }, bubbles),
					E('div', [replyIn, replyCount, E('div', { 'style': 'margin-top:6px;' }, [replyBtn, replyOut])])
				]));
				return;
			}

			if (state.tab === 'conversations') {
				var convs = filterList(state.conversations, function(c) { return c.peer + ' ' + c.last_body; });
				if (!convs.length) {
					contentEl.appendChild(E('div', { 'style': 'padding:16px; color:#888;' }, _('No SMS conversations yet. Click "New SMS" to send or wait for an incoming SMS.')));
					return;
				}
				var rows = [
					E('tr', { 'class': 'tr table-titles' }, [
						E('th', { 'class': 'th' }, _('Contact / Number')),
						E('th', { 'class': 'th' }, _('Last Message')),
						E('th', { 'class': 'th' }, _('Count')),
						E('th', { 'class': 'th' }, _('Updated')),
						E('th', { 'class': 'th' }, _('Action'))
					])
				];
				convs.forEach(function(cv) {
					var badge = cv.unread_count > 0 ? E('span', { 'style': 'margin-left:6px; padding:1px 6px; border-radius:8px; background:#d9534f; color:#fff; font-size:11px;' }, String(cv.unread_count)) : '';
					rows.push(E('tr', { 'class': 'tr', 'style': cv.unread_count > 0 ? 'font-weight:bold;' : '' }, [
						E('td', { 'class': 'td' }, [E('a', { 'href': '#', 'click': function(ev) { ev.preventDefault(); openThread(cv.peer); } }, cv.peer), badge]),
						E('td', { 'class': 'td', 'style': 'max-width:420px; white-space:nowrap; overflow:hidden; text-overflow:ellipsis;' }, (cv.last_direction === 'out' ? 'You: ' : '') + cv.last_body),
						E('td', { 'class': 'td' }, String(cv.message_count)),
						E('td', { 'class': 'td', 'style': 'font-size:12px;' }, fmtTime(cv.timestamp)),
						E('td', { 'class': 'td' }, E('button', { 'class': 'cbi-button', 'click': function() { openThread(cv.peer); } }, _('Open')))
					]));
				});
				contentEl.appendChild(E('table', { 'class': 'table' }, rows));
				return;
			}

			var filtered = state.messages.filter(function(m) {
				if (state.tab === 'inbox') return m.direction === 'in';
				if (state.tab === 'sent') return m.direction === 'out';
				return true;
			});
			contentEl.appendChild(renderMsgTable(filterList(filtered, function(m) { return m.peer + ' ' + m.body; })));
		}

		// Token Box
		tokenBox.appendChild(E('legend', _('Android App / HTTP API Token')));
		tokenBox.appendChild(E('div', { 'style': 'display:flex; gap:8px; align-items:center; flex-wrap:wrap;' }, [
			E('span', _('Bearer / X-API-Key Token: ')),
			tokenPre,
			E('button', {
				'class': 'cbi-button cbi-button-negative',
				'click': function() {
					apiFetch('/sms/token/rotate', { method: 'POST' }).then(function(r) {
						state.tokenVal = r.token || '';
						tokenPre.textContent = state.tokenVal;
					});
				}
			}, _('Rotate Token'))
		]));

		searchIn.addEventListener('input', function() {
			state.search = searchIn.value.trim();
			renderBody();
		});

		updateHeader();
		renderBody();

		if (!window._oduSmsPoller) {
			window._oduSmsPoller = setInterval(function() {
				if (!document.body.contains(contentEl)) {
					clearInterval(window._oduSmsPoller);
					window._oduSmsPoller = null;
					return;
				}
				reloadAll(true);
			}, 5000);
		}

		return E('div', { 'class': 'cbi-map' }, [
			E('h2', [_('Zyxel ODU SMS Gateway'), unreadBadge]),
			notifyEl,
			E('div', { 'style': 'margin-bottom:12px; display:flex; flex-wrap:wrap; gap:8px; align-items:center;' }, [
				E('button', {
					'class': 'cbi-button cbi-button-apply',
					'click': function() { composeBox.style.display = (composeBox.style.display === 'none') ? 'block' : 'none'; }
				}, _('New SMS')),
				E('button', {
					'class': 'cbi-button cbi-button-action',
					'click': function() { notifyEl.style.display = 'none'; reloadAll(false); }
				}, _('Refresh')),
				E('button', {
					'class': 'cbi-button',
					'click': function() {
						if (tokenBox.style.display === 'none') {
							tokenBox.style.display = 'block';
							apiFetch('/sms/token').then(function(r) { tokenPre.textContent = r.token || ''; });
						} else {
							tokenBox.style.display = 'none';
						}
					}
				}, _('API Token')),
				statusEl
			]),
			tokenBox,
			composeBox,
			E('div', { 'style': 'margin-bottom:10px; display:flex; flex-wrap:wrap; gap:6px; align-items:center;' }, [
				E('button', { 'class': 'cbi-button', 'click': function() { state.tab = 'conversations'; state.selectedPeer = null; renderBody(); } }, _('Conversations')),
				E('button', { 'class': 'cbi-button', 'click': function() { state.tab = 'inbox'; state.selectedPeer = null; renderBody(); } }, _('Inbox')),
				E('button', { 'class': 'cbi-button', 'click': function() { state.tab = 'sent'; state.selectedPeer = null; renderBody(); } }, _('Sent')),
				searchIn
			]),
			E('fieldset', { 'class': 'cbi-section' }, [contentEl])
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
