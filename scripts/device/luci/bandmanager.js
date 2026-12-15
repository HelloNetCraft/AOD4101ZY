'use strict';
'require view';
'require fs';
'require ui';

var BAND_RANGES = {
	LTE: {
		1: [0, 599],
		3: [1200, 1949],
		5: [2400, 2649],
		8: [3450, 3799],
		40: [38650, 39649],
		41: [39650, 41589]
	},
	NR: {
		1: [422000, 434000],
		3: [361000, 376000],
		5: [173800, 178800],
		8: [185000, 192000],
		28: [151600, 160600],
		40: [460000, 480000],
		78: [620000, 653333]
	}
};

var LTE_SUPPORTED = [
	{ band: 1, label: 'B1 (2100 MHz FDD — Airtel/Vodafone)' },
	{ band: 3, label: 'B3 (1800 MHz FDD — Jio/Airtel primary FDD)' },
	{ band: 40, label: 'B40 (2300 MHz TDD — Jio high-capacity TDD)' }
];

var NR_SUPPORTED = [
	{ band: 1, label: 'n1 (2100 MHz FDD)' },
	{ band: 3, label: 'n3 (1800 MHz FDD)' },
	{ band: 40, label: 'n40 (2300 MHz TDD)' },
	{ band: 78, label: 'n78 (3500 MHz TDD — 5G SA/NSA primary)' }
];

var UMTS_SUPPORTED = [
	{ band: 1, label: 'B1 (2100 MHz)' },
	{ band: 5, label: 'B5 (850 MHz)' },
	{ band: 8, label: 'B8 (900 MHz)' }
];

var AT_PRESETS = [
	{ label: 'Band Masks (EPBSEH)', cmd: 'AT+EPBSEH?' },
	{ label: 'Serving Cells (6,3)', cmd: 'AT+EDMFAPP=6,3' },
	{ label: 'Carrier Detail (6,10)', cmd: 'AT+EDMFAPP=6,10' },
	{ label: 'Scaled Signal (CESQ)', cmd: 'AT+CESQ' },
	{ label: 'LTE Signal (ECSQ)', cmd: 'AT+ECSQ' },
	{ label: 'CSQ RSSI', cmd: 'AT+CSQ' },
	{ label: 'Operator (COPS)', cmd: 'AT+COPS?' },
	{ label: 'RAT Mode (ERAT)', cmd: 'AT+ERAT?' },
	{ label: 'Cell Lock (EMMCHLCK)', cmd: 'AT+EMMCHLCK?' },
	{ label: 'Temperatures (QTEMP)', cmd: 'AT+QTEMP' },
	{ label: 'SIM Status (CPIN)', cmd: 'AT+CPIN?' },
	{ label: 'SIM Slot (ESIMMAP)', cmd: 'AT+ESIMMAP?' },
	{ label: '4G Reg (CEREG)', cmd: 'AT+CEREG?' },
	{ label: '5G Reg (C5GREG)', cmd: 'AT+C5GREG?' },
	{ label: 'PS Attach (CGATT)', cmd: 'AT+CGATT?' },
	{ label: 'Radio State (CFUN)', cmd: 'AT+CFUN?' },
	{ label: 'PDP Context (CGCONTRDP)', cmd: 'AT+CGCONTRDP' },
	{ label: 'APN Profiles (CGDCONT)', cmd: 'AT+CGDCONT?' },
	{ label: 'Modem Info (CGMM/CGMR)', cmd: 'AT+CGMM' }
];

function atExec(cmd) {
	return fs.exec('/usr/bin/mipc_wan_cli', ['--at_cmd=' + cmd]).then(function(res) {
		return (res && res.stdout) ? res.stdout.replace(/\r/g, '') : '';
	}, function() {
		return '';
	});
}

function runSequential(cmds) {
	var results = {};
	var chain = Promise.resolve();
	cmds.forEach(function(cmd) {
		chain = chain.then(function() {
			return atExec(cmd).then(function(out) {
				results[cmd] = out;
			});
		});
	});
	return chain.then(function() { return results; });
}

function matchBandForArfcn(arfcn) {
	var out = [];
	var r;
	for (r in BAND_RANGES.NR) {
		if (arfcn >= BAND_RANGES.NR[r][0] && arfcn <= BAND_RANGES.NR[r][1])
			out.push({ tech: 'NR', band: parseInt(r, 10), label: 'n' + r });
	}
	for (r in BAND_RANGES.LTE) {
		if (arfcn >= BAND_RANGES.LTE[r][0] && arfcn <= BAND_RANGES.LTE[r][1])
			out.push({ tech: 'LTE', band: parseInt(r, 10), label: 'B' + r });
	}
	return out;
}

function parseServingCells(raw) {
	if (!raw) return [];
	var m = raw.match(/\+EDMFAPP:\s*6,3,([^\r\n]+)/);
	if (!m) return [];
	var p = m[1].split(',').map(function(s) { return parseInt(s.trim(), 10); });
	var seen = {};
	var cells = [];

	for (var i = 7; i < p.length; i++) {
		var arfcn = p[i];
		if (isNaN(arfcn) || arfcn <= 0) continue;
		var cands = matchBandForArfcn(arfcn);
		if (!cands.length) continue;

		var band = p[i - 5];
		var pci = p[i - 1];
		var marker = p[i - 7];
		if (isNaN(pci) || pci < 0 || pci > 1007) continue;
		if (marker !== 0 && marker !== 1 && marker !== 2) continue;

		for (var c = 0; c < cands.length; c++) {
			if (cands[c].band === band) {
				var key = cands[c].label + ':' + pci + ':' + arfcn;
				if (!seen[key]) {
					seen[key] = true;
					cells.push({
						tech: cands[c].tech,
						bandLabel: cands[c].label,
						pci: pci,
						arfcn: arfcn
					});
				}
				break;
			}
		}
	}
	return cells;
}

function parseBandMasks(raw) {
	var m = (raw || '').match(/\+EPBSEH:\s*"([^"]*)","([^"]*)","([^"]*)","([^"]*)"/);
	if (!m) return { gsm: '00000082', umts: '00000091', lte: '0000000500000080', nr: '000000050000008000002000' };
	return { gsm: m[1], umts: m[2], lte: m[3], nr: m[4] };
}

function isBandSet(hexStr, bandNum) {
	if (!hexStr || bandNum < 1) return false;
	var bit = bandNum - 1;
	var wordIdx = Math.floor(bit / 32);
	var bitInWord = bit % 32;
	var words = hexStr.match(/.{1,8}/g) || [];
	if (wordIdx >= words.length) return false;
	var val = parseInt(words[wordIdx], 16) >>> 0;
	return ((val >>> bitInWord) & 1) === 1;
}

function encodeBandMask(selectedBands, minWords) {
	var maxBand = 0;
	selectedBands.forEach(function(b) { if (b > maxBand) maxBand = b; });
	var numWords = Math.max(minWords || 1, Math.ceil(maxBand / 32));
	var words = [];
	for (var w = 0; w < numWords; w++) words.push(0);
	selectedBands.forEach(function(b) {
		var bit = b - 1;
		var wi = Math.floor(bit / 32);
		words[wi] = (words[wi] | (1 << (bit % 32))) >>> 0;
	});
	while (words.length > (minWords || 1) && words[words.length - 1] === 0)
		words.pop();
	return words.map(function(w) {
		var h = (w >>> 0).toString(16).toLowerCase();
		while (h.length < 8) h = '0' + h;
		return h;
	}).join('');
}

function parseSignal(copsRaw, csqRaw, cesqRaw, edm10Raw) {
	var res = { is5G: false, rssi: null, nrRsrp: null, nrRsrq: null, nrSinr: null, lteRsrpList: [], lteRsrq: null };
	var copsM = (copsRaw || '').match(/\+COPS:\s*\d+,\d+,"[^"]*",(\d+)/);
	if (copsM && parseInt(copsM[1], 10) >= 11) res.is5G = true;

	var csqM = (csqRaw || '').match(/\+CSQ:\s*(\d+),/);
	if (csqM) {
		var ci = parseInt(csqM[1], 10);
		if (ci >= 0 && ci <= 31) res.rssi = -113 + ci * 2;
	}

	var cesqM = (cesqRaw || '').match(/\+CESQ:\s*([^\r\n]+)/);
	if (cesqM) {
		var p = cesqM[1].split(',').map(function(s) { return parseInt(s.trim(), 10); });
		if (p.length >= 9 && !isNaN(p[6]) && p[6] !== 255 && p[6] <= 126) {
			res.is5G = true;
			res.nrRsrp = -156 + p[6];
			if (!isNaN(p[7]) && p[7] !== 255 && p[7] <= 127) res.nrRsrq = (-43 + p[7] / 2).toFixed(1);
			if (!isNaN(p[8]) && p[8] !== 255 && p[8] <= 127) res.nrSinr = (-23.5 + p[8] / 2).toFixed(1);
		}
		if (!res.is5G && p.length >= 5 && !isNaN(p[4]) && p[4] !== 255 && p[4] <= 34) {
			res.lteRsrq = (-19.5 + p[4] / 2).toFixed(1);
		}
	}

	if (edm10Raw) {
		var lines = edm10Raw.split('\n');
		for (var i = 0; i < lines.length; i++) {
			var em = lines[i].match(/\+EDMFAPP:\s*6,10,"([^"]+)",[^,]+,[^,]+,[^,]+,[^,]+,[^,]+,[^,]+,(-?\d+)/);
			if (em) {
				var role = em[1];
				var val = parseInt(em[2], 10);
				if (role.indexOf('LTE') === 0 && !isNaN(val) && val > -150 && val < -20) {
					res.lteRsrpList.push({ role: role, rsrp: val });
				}
			}
		}
	}
	return res;
}

function rsrpQuality(v) {
	if (v >= -85) return 'Excellent';
	if (v >= -98) return 'Good';
	if (v >= -108) return 'Fair';
	return 'Poor';
}

function rsrqQuality(v) {
	var f = parseFloat(v);
	if (f >= -10) return 'Good';
	if (f >= -15) return 'Fair';
	return 'Poor';
}

function maskId(s) {
	if (!s || s.length < 8) return s || '-';
	return s.slice(0, 4) + '••••••••' + s.slice(-4);
}

return view.extend({
	load: function() {
		return runSequential([
			'AT+COPS?',
			'AT+ERAT?',
			'AT+ESIMMAP?',
			'AT+EPBSEH?',
			'AT+EDMFAPP=6,3',
			'AT+EDMFAPP=6,10',
			'AT+CESQ',
			'AT+CSQ',
			'AT+CGDCONT?',
			'AT+CIMI',
			'AT+CCID'
		]);
	},

	render: function(data) {
		var copsM = (data['AT+COPS?'] || '').match(/\+COPS:\s*\d+,\d+,"([^"]*)",(\d+)/);
		var operator = copsM ? copsM[1] : 'Searching...';
		var actCode = copsM ? parseInt(copsM[2], 10) : -1;
		var ratLabel = (actCode >= 11) ? '5G NR' : (actCode === 7 ? '4G LTE' : ('ACT ' + actCode));

		var eratM = (data['AT+ERAT?'] || '').match(/\+ERAT:\s*\d+,\d+,(\d+)/);
		var currentRatMode = eratM ? eratM[1] : '19';

		var simMapM = (data['AT+ESIMMAP?'] || '').match(/\+ESIMMAP:\s*(\d+)/);
		var simSlot = simMapM ? (simMapM[1] === '1' ? 'Physical USIM (Slot 1)' : (simMapM[1] === '2' ? 'Embedded eSIM (Slot 2)' : 'Slot ' + simMapM[1])) : '-';

		var apnM = (data['AT+CGDCONT?'] || '').match(/\+CGDCONT:\s*1,"[^"]*","([^"]*)"/);
		var apn = apnM ? apnM[1] : '-';

		var imsiM = (data['AT+CIMI'] || '').match(/\b(\d{14,16})\b/);
		var imsiVal = imsiM ? imsiM[1] : '';
		var ccidM = (data['AT+CCID'] || '').match(/\+CCID:\s*"?([0-9A-Za-z]+)"?/);
		var ccidVal = ccidM ? ccidM[1] : '';

		var masks = parseBandMasks(data['AT+EPBSEH?']);
		var cells = parseServingCells(data['AT+EDMFAPP=6,3']);
		var sig = parseSignal(data['AT+COPS?'], data['AT+CSQ'], data['AT+CESQ'], data['AT+EDMFAPP=6,10']);

		var servingBands = {};
		cells.forEach(function(c) { servingBands[c.bandLabel] = true; });

		var idVisible = false;
		var imsiSpan = E('span', {}, maskId(imsiVal));
		var ccidSpan = E('span', {}, maskId(ccidVal));
		var maskBtn = E('button', {
			'class': 'cbi-button',
			'style': 'margin-left:10px;',
			'click': function() {
				idVisible = !idVisible;
				imsiSpan.textContent = idVisible ? (imsiVal || '-') : maskId(imsiVal);
				ccidSpan.textContent = idVisible ? (ccidVal || '-') : maskId(ccidVal);
				maskBtn.textContent = idVisible ? _('Hide') : _('Show');
			}
		}, _('Show'));

		var outMsg = E('div', { 'id': 'bm-status', 'style': 'margin:10px 0; font-weight:bold;' });
		var ratSelect = E('select', { 'class': 'cbi-input-select', 'id': 'bm-rat' }, [
			E('option', { 'value': '19', 'selected': currentRatMode === '19' ? 'selected' : null }, '4G + 5G Auto (19)'),
			E('option', { 'value': '15', 'selected': currentRatMode === '15' ? 'selected' : null }, '5G SA Only (15)'),
			E('option', { 'value': '14', 'selected': currentRatMode === '14' ? 'selected' : null }, '4G + 5G NSA (14)'),
			E('option', { 'value': '3',  'selected': currentRatMode === '3'  ? 'selected' : null }, '4G LTE Only (3)')
		]);

		var lteChecks = {}, nrChecks = {}, umtsChecks = {};

		function makeBandRows(list, maskHex, prefix, store) {
			return list.map(function(item) {
				var tag = prefix + item.band;
				var checked = isBandSet(maskHex, item.band);
				var cb = E('input', { 'type': 'checkbox', 'checked': checked ? 'checked' : null });
				store[item.band] = cb;
				var badge = servingBands[tag]
					? E('span', { 'class': 'label success', 'style': 'margin-left:8px;' }, 'SERVING')
					: '';
				return E('tr', { 'class': 'tr' }, [
					E('td', { 'class': 'td left', 'width': '40%' }, [cb, ' ', E('strong', tag)]),
					E('td', { 'class': 'td left' }, [item.label, badge])
				]);
			});
		}

		function applySelectedBands() {
			var lteSel = [], nrSel = [], umtsSel = [];
			LTE_SUPPORTED.forEach(function(b) { if (lteChecks[b.band].checked) lteSel.push(b.band); });
			NR_SUPPORTED.forEach(function(b) { if (nrChecks[b.band].checked) nrSel.push(b.band); });
			UMTS_SUPPORTED.forEach(function(b) { if (umtsChecks[b.band].checked) umtsSel.push(b.band); });

			var lteMask = encodeBandMask(lteSel, 1);
			var nrMask = encodeBandMask(nrSel, 1);
			var umtsMask = encodeBandMask(umtsSel, 1);
			var cmd = 'AT+EPBSEH="' + masks.gsm + '","' + umtsMask + '","' + lteMask + '","' + nrMask + '"';

			outMsg.textContent = _('Applying band masks (NO leading comma): ') + cmd + ' ...';
			return atExec(cmd).then(function(res) {
				if (res.indexOf('OK') !== -1) {
					outMsg.style.color = '#5cb85c';
					outMsg.textContent = _('Band masks applied: ') + cmd + ' -> OK';
				} else {
					outMsg.style.color = '#d9534f';
					outMsg.textContent = _('Modem rejected command: ') + res;
				}
			}, function(err) {
				outMsg.style.color = '#d9534f';
				outMsg.textContent = _('Execution error: ') + String(err);
			});
		}

		function setPreset(lteList, nrList) {
			LTE_SUPPORTED.forEach(function(b) { lteChecks[b.band].checked = (lteList.indexOf(b.band) !== -1); });
			NR_SUPPORTED.forEach(function(b) { nrChecks[b.band].checked = (nrList.indexOf(b.band) !== -1); });
		}

		// Signal table in strict order: RSSI (CSQ) -> SS-RSRP -> SS-RSRQ -> SS-SINR (5G only)
		var sigRows = [];
		sigRows.push([_('RSSI (CSQ)'), (sig.rssi !== null) ? (sig.rssi + ' dBm') : '-']);

		if (sig.is5G) {
			sigRows.push([_('SS-RSRP'), (sig.nrRsrp !== null) ? ('%d dBm (%s)'.format(sig.nrRsrp, rsrpQuality(sig.nrRsrp))) : '-']);
			sigRows.push([_('SS-RSRQ'), (sig.nrRsrq !== null) ? ('%s dB (%s)'.format(sig.nrRsrq, rsrqQuality(sig.nrRsrq))) : '-']);
			if (sig.nrSinr !== null)
				sigRows.push([_('SS-SINR'), '%s dB'.format(sig.nrSinr)]);
		} else {
			var rsrpStr = sig.lteRsrpList.length
				? sig.lteRsrpList.map(function(x) { return '%s %d dBm (%s)'.format(x.role, x.rsrp, rsrpQuality(x.rsrp)); }).join('  ·  ')
				: '-';
			sigRows.push([_('SS-RSRP'), rsrpStr]);
			sigRows.push([_('SS-RSRQ'), (sig.lteRsrq !== null) ? ('%s dB (%s)'.format(sig.lteRsrq, rsrqQuality(sig.lteRsrq))) : '-']);
		}

		var cellStr = cells.length
			? cells.map(function(c, i) { return '%s %s · PCI %d · ARFCN %d'.format(i === 0 ? 'PCC' : 'SCC ' + i, c.bandLabel, c.pci, c.arfcn); }).join(' | ')
			: _('No active serving carrier reported');

		var diagOut = E('pre', { 'style': 'background:#111; color:#e6e6e6; padding:10px; border-radius:4px; max-height:220px; overflow:auto; margin-top:8px;' },
			_('Click any diagnostic button above to query the modem sequentially via mipc_wan_cli.'));
		var customAtIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': 'AT+QTEMP', 'style': 'width:260px;' });

		var diagBtns = AT_PRESETS.map(function(p) {
			return E('button', {
				'class': 'cbi-button',
				'click': function() {
					diagOut.textContent = '> ' + p.cmd + ' ...';
					atExec(p.cmd).then(function(r) {
						diagOut.textContent = '$ mipc_wan_cli --at_cmd="' + p.cmd + '"\n' + (r ? r.trim() : '(empty)');
					});
				}
			}, p.label);
		});

		return E('div', { 'class': 'cbi-map' }, [
			E('h2', _('MediaTek T750 / RG500L-ARS Band Manager')),
			E('div', { 'style': 'margin-bottom:12px;' }, [
				E('button', {
					'class': 'cbi-button cbi-button-action',
					'click': function() { window.location.reload(); }
				}, _('Refresh')),
				E('span', { 'style': 'margin-left:10px; color:#666;' }, _('Updated: ') + new Date().toLocaleTimeString())
			]),

			E('fieldset', { 'class': 'cbi-section' }, [
				E('legend', _('Connection, SIM & Serving Carriers')),
				E('table', { 'class': 'table' }, [
					E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left', 'width': '33%' }, _('Operator & RAT')), E('td', { 'class': 'td left' }, operator + ' (' + ratLabel + ')')]),
					E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left' }, _('SIM Slot & APN')), E('td', { 'class': 'td left' }, simSlot + '  ·  APN: ' + apn)]),
					E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left' }, _('IMSI / ICCID')), E('td', { 'class': 'td left' }, ['IMSI: ', imsiSpan, '  ·  ICCID: ', ccidSpan, maskBtn])]),
					E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left' }, _('Serving Carriers')), E('td', { 'class': 'td left' }, cellStr)]),
					E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left' }, _('Current Masks')), E('td', { 'class': 'td left' }, E('code', '%s | %s | %s | %s'.format(masks.gsm, masks.umts, masks.lte, masks.nr)))])
				])
			]),

			E('fieldset', { 'class': 'cbi-section' }, [
				E('legend', _('Signal')),
				E('table', { 'class': 'table' }, sigRows.map(function(r) {
					return E('tr', { 'class': 'tr' }, [
						E('td', { 'class': 'td left', 'width': '33%' }, r[0]),
						E('td', { 'class': 'td left' }, r[1])
					]);
				}))
			]),

			E('fieldset', { 'class': 'cbi-section' }, [
				E('legend', _('Quick Presets & RAT Mode')),
				E('div', { 'style': 'margin-bottom:10px; display:flex; flex-wrap:wrap; gap:6px;' }, [
					E('button', { 'class': 'cbi-button', 'click': function() { setPreset([1, 3, 40], [1, 3, 40, 78]); } }, 'All Supported (B1+B3+B40 / n1+n3+n40+n78)'),
					E('button', { 'class': 'cbi-button', 'click': function() { setPreset([3, 40], [78]); } }, 'Jio (B3+B40 / n78)'),
					E('button', { 'class': 'cbi-button', 'click': function() { setPreset([3, 40], []); } }, '4G LTE (B3+B40)'),
					E('button', { 'class': 'cbi-button', 'click': function() { setPreset([], [78]); } }, '5G NR n78 Only')
				]),
				E('div', { 'style': 'margin-bottom:10px;' }, [
					ratSelect, ' ',
					E('button', {
						'class': 'cbi-button cbi-button-apply',
						'click': function() {
							var mode = ratSelect.value;
							outMsg.textContent = _('Setting RAT mode ') + mode + ' ...';
							fs.exec('/usr/bin/mipc_wan_cli', ['--nw_set_rat', mode]).then(function(r) {
								outMsg.style.color = '#5cb85c';
								outMsg.textContent = _('RAT mode ') + mode + ': ' + ((r && r.stdout) || 'done');
							}, function(e) {
								outMsg.style.color = '#d9534f';
								outMsg.textContent = String(e);
							});
						}
					}, _('Apply RAT'))
				]),
				E('div', { 'style': 'font-size:12px; color:#666;' },
					_('Hardware/Network Note: Jio uses LTE B3+B40 and 5G n78 (B1 is Airtel/Vi-only here; B5/B8 LTE & n28 NR are unsupported by this ODU hardware/firmware).'))
			]),

			E('fieldset', { 'class': 'cbi-section' }, [
				E('legend', _('4G LTE Supported Bands')),
				E('table', { 'class': 'table' }, makeBandRows(LTE_SUPPORTED, masks.lte, 'B', lteChecks))
			]),

			E('fieldset', { 'class': 'cbi-section' }, [
				E('legend', _('5G NR Supported Bands (n28 RF filter absent on F4101)')),
				E('table', { 'class': 'table' }, makeBandRows(NR_SUPPORTED, masks.nr, 'n', nrChecks))
			]),

			E('fieldset', { 'class': 'cbi-section' }, [
				E('legend', _('3G UMTS Supported Bands')),
				E('table', { 'class': 'table' }, makeBandRows(UMTS_SUPPORTED, masks.umts, 'B', umtsChecks))
			]),

			E('div', { 'style': 'margin-top:12px; margin-bottom:16px;' }, [
				E('button', { 'class': 'cbi-button cbi-button-apply', 'click': applySelectedBands }, _('Apply Band Masks')),
				outMsg
			]),

			E('fieldset', { 'class': 'cbi-section' }, [
				E('legend', _('AT Modem Diagnostics (19 Verified Sequential Queries)')),
				E('div', { 'style': 'display:flex; flex-wrap:wrap; gap:6px; margin-bottom:10px;' }, diagBtns),
				E('div', { 'style': 'display:flex; gap:6px; align-items:center;' }, [
					customAtIn,
					E('button', {
						'class': 'cbi-button cbi-button-action',
						'click': function() {
							var c = customAtIn.value.trim();
							if (!c || !/^AT/i.test(c)) {
								diagOut.textContent = _('Enter a valid AT command starting with AT.');
								return;
							}
							diagOut.textContent = '> ' + c + ' ...';
							atExec(c).then(function(r) {
								diagOut.textContent = '$ mipc_wan_cli --at_cmd="' + c + '"\n' + (r ? r.trim() : '(empty)');
							});
						}
					}, _('Run AT Command'))
				]),
				diagOut
			]),

			E('div', { 'style': 'margin-top:14px; font-size:11px; color:#777; border-top:1px solid #ddd; padding-top:8px;' },
				_('SS-RSRP / SS-RSRQ / SS-SINR on 5G via AT+CESQ slots 7-9; on 4G LTE via AT+EDMFAPP=6,10 (RSRP) & AT+CESQ slot 5 (RSRQ, no fake SINR). Serving cell decoded via ARFCN-anchored EDMFAPP=6,3. Queries execute sequentially on load/click only.'))
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
