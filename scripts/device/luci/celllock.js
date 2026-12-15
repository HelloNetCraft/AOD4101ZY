'use strict';
'require view';
'require fs';

var BAND_RANGES = {
	LTE: { 1: [0, 599], 3: [1200, 1949], 5: [2400, 2649], 8: [3450, 3799], 40: [38650, 39649], 41: [39650, 41589] },
	NR: { 1: [422000, 434000], 3: [361000, 376000], 5: [173800, 178800], 8: [185000, 192000], 28: [151600, 160600], 40: [460000, 480000], 78: [620000, 653333] }
};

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
			return atExec(cmd).then(function(out) { results[cmd] = out; });
		});
	});
	return chain.then(function() { return results; });
}

function matchBandForArfcn(arfcn) {
	var out = [], r;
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
	var seen = {}, cells = [];
	for (var i = 7; i < p.length; i++) {
		var arfcn = p[i];
		if (isNaN(arfcn) || arfcn <= 0) continue;
		var cands = matchBandForArfcn(arfcn);
		if (!cands.length) continue;
		var band = p[i - 5], pci = p[i - 1], marker = p[i - 7];
		if (isNaN(pci) || pci < 0 || pci > 1007 || (marker !== 0 && marker !== 1 && marker !== 2)) continue;
		for (var c = 0; c < cands.length; c++) {
			if (cands[c].band === band) {
				var key = cands[c].label + ':' + pci + ':' + arfcn;
				if (!seen[key]) {
					seen[key] = true;
					cells.push({ tech: cands[c].tech, bandLabel: cands[c].label, pci: pci, arfcn: arfcn });
				}
				break;
			}
		}
	}
	return cells;
}

return view.extend({
	load: function() {
		return runSequential([
			'AT+EMMCHLCK?',
			'AT+COPS?',
			'AT+EDMFAPP=6,3',
			'AT+EDMFAPP=6,10',
			'AT+CESQ',
			'AT+CSQ'
		]);
	},

	render: function(data) {
		var lockM = (data['AT+EMMCHLCK?'] || '').match(/\+EMMCHLCK:\s*([^\r\n]+)/);
		var lockState = lockM ? lockM[1].trim() : 'Unknown';
		var copsM = (data['AT+COPS?'] || '').match(/\+COPS:\s*\d+,\d+,"([^"]*)",(\d+)/);
		var operator = copsM ? copsM[1] : '-';
		var actCode = copsM ? parseInt(copsM[2], 10) : -1;
		var is5GCops = (actCode >= 11);

		var cells = parseServingCells(data['AT+EDMFAPP=6,3']);
		var pcc = cells.length ? cells[0] : { tech: 'NR', bandLabel: '-', arfcn: '', pci: '' };

		var ratSel = E('select', { 'class': 'cbi-input-select' }, [
			E('option', { 'value': '2', 'selected': pcc.tech === 'NR' ? 'selected' : null }, '5G NR SA (RAT 2)'),
			E('option', { 'value': '1', 'selected': pcc.tech === 'LTE' ? 'selected' : null }, '4G LTE (RAT 1)')
		]);
		var arfcnIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': String(pcc.arfcn || '') });
		var pciIn = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': String(pcc.pci || '') });
		var statusOut = E('div', { 'style': 'margin-top:10px; font-weight:bold;' });

		var csqM = (data['AT+CSQ'] || '').match(/\+CSQ:\s*(\d+),/);
		var rssiStr = (csqM && parseInt(csqM[1], 10) < 32) ? ((-113 + parseInt(csqM[1], 10) * 2) + ' dBm') : '-';
		var cesqM = (data['AT+CESQ'] || '').match(/\+CESQ:\s*([^\r\n]+)/);
		var nrRsrp = null, nrRsrq = null, nrSinr = null, lteRsrq = null;
		if (cesqM) {
			var pts = cesqM[1].split(',').map(function(s) { return parseInt(s.trim(), 10); });
			if (pts.length >= 9 && !isNaN(pts[6]) && pts[6] !== 255 && pts[6] <= 126) {
				nrRsrp = -156 + pts[6];
				if (!isNaN(pts[7]) && pts[7] !== 255 && pts[7] <= 127) nrRsrq = (-43 + pts[7] / 2).toFixed(1);
				if (!isNaN(pts[8]) && pts[8] !== 255 && pts[8] <= 127) nrSinr = (-23.5 + pts[8] / 2).toFixed(1);
			}
			if (!is5GCops && nrRsrp === null && pts.length >= 5 && !isNaN(pts[4]) && pts[4] !== 255 && pts[4] <= 34) {
				lteRsrq = (-19.5 + pts[4] / 2).toFixed(1);
			}
		}

		var lteRsrps = [];
		var edmLines = (data['AT+EDMFAPP=6,10'] || '').split('\n');
		for (var li = 0; li < edmLines.length; li++) {
			var lm = edmLines[li].match(/\+EDMFAPP:\s*6,10,"([^"]+)",[^,]+,[^,]+,[^,]+,[^,]+,[^,]+,[^,]+,(-?\d+)/);
			if (lm && lm[1].indexOf('LTE') === 0)
				lteRsrps.push(lm[1] + ' ' + lm[2] + ' dBm');
		}

		// Consistent signal order: RSSI (CSQ) -> SS-RSRP -> SS-RSRQ -> SS-SINR (5G only)
		var sigRows = [
			[_('RSSI (CSQ)'), rssiStr],
			[_('SS-RSRP'), (nrRsrp !== null) ? (nrRsrp + ' dBm') : (lteRsrps.length ? lteRsrps.join(' · ') : '-')],
			[_('SS-RSRQ'), (nrRsrq !== null) ? (nrRsrq + ' dB') : (lteRsrq ? (lteRsrq + ' dB') : '-')]
		];
		if (nrSinr !== null) sigRows.push([_('SS-SINR'), nrSinr + ' dB']);

		var cellBtns = cells.map(function(c, idx) {
			var tag = (idx === 0 ? 'PCC ' : 'SCC ' + idx + ' ') + c.bandLabel + ' (PCI ' + c.pci + ' / ' + c.arfcn + ')';
			return E('button', {
				'class': 'cbi-button',
				'click': function() {
					ratSel.value = (c.tech === 'NR') ? '2' : '1';
					arfcnIn.value = String(c.arfcn);
					pciIn.value = String(c.pci);
				}
			}, tag);
		});

		return E('div', { 'class': 'cbi-map' }, [
			E('h2', _('MediaTek Cell / Tower Lock')),
			E('div', { 'style': 'margin-bottom:12px;' }, [
				E('button', { 'class': 'cbi-button cbi-button-action', 'click': function() { window.location.reload(); } }, _('Refresh')),
				E('span', { 'style': 'margin-left:10px; color:#666;' }, _('Operator: ') + operator)
			]),
			E('fieldset', { 'class': 'cbi-section' }, [
				E('legend', _('Current Lock & Signal')),
				E('table', { 'class': 'table' }, [
					E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left', 'width': '33%' }, _('Lock Status')), E('td', { 'class': 'td left' }, (lockState === '0') ? _('Unlocked (0 - Automatic)') : _('LOCKED (' + lockState + ')'))]),
					E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left' }, _('Serving Cells')), E('td', { 'class': 'td left' }, cells.length ? cells.map(function(c, i) { return '%s %s · PCI %d · ARFCN %d'.format(i === 0 ? 'PCC' : 'SCC ' + i, c.bandLabel, c.pci, c.arfcn); }).join(' | ') : '-')])
				].concat(sigRows.map(function(r) {
					return E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left' }, r[0]), E('td', { 'class': 'td left' }, r[1])]);
				})))
			]),
			E('fieldset', { 'class': 'cbi-section' }, [
				E('legend', _('Configure Tower Lock (AT+EMMCHLCK)')),
				cellBtns.length ? E('div', { 'style': 'margin-bottom:10px; display:flex; flex-wrap:wrap; gap:6px;' }, [
					E('span', { 'style': 'line-height:28px; color:#666;' }, _('Fill from active cell: '))
				].concat(cellBtns)) : '',
				E('table', { 'class': 'table' }, [
					E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left', 'width': '33%' }, _('RAT Mode')), E('td', { 'class': 'td left' }, ratSel)]),
					E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left' }, _('ARFCN / EARFCN')), E('td', { 'class': 'td left' }, arfcnIn)]),
					E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left' }, _('Physical Cell ID (PCI)')), E('td', { 'class': 'td left' }, pciIn)])
				]),
				E('div', { 'style': 'margin-top:10px;' }, [
					E('button', {
						'class': 'cbi-button cbi-button-apply',
						'click': function() {
							var a = arfcnIn.value.trim(), p = pciIn.value.trim();
							if (!/^\d+$/.test(a) || !/^\d+$/.test(p)) {
								statusOut.style.color = '#d9534f';
								statusOut.textContent = _('ARFCN and PCI must be numeric.');
								return;
							}
							var cmd = 'AT+EMMCHLCK=1,' + ratSel.value + ',0,' + a + ',' + p;
							statusOut.textContent = _('Sending ') + cmd + ' ...';
							atExec(cmd).then(function(r) {
								statusOut.style.color = (r.indexOf('OK') !== -1) ? '#5cb85c' : '#d9534f';
								statusOut.textContent = cmd + ' -> ' + r.trim();
							});
						}
					}, _('Lock Cell')),
					' ',
					E('button', {
						'class': 'cbi-button cbi-button-reset',
						'click': function() {
							statusOut.textContent = _('Sending AT+EMMCHLCK=0 ...');
							atExec('AT+EMMCHLCK=0').then(function(r) {
								statusOut.style.color = (r.indexOf('OK') !== -1) ? '#5cb85c' : '#d9534f';
								statusOut.textContent = 'AT+EMMCHLCK=0 -> ' + r.trim();
							});
						}
					}, _('Unlock Cell')),
					statusOut
				])
			])
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
