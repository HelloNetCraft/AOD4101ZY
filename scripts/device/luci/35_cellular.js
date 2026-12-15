'use strict';
'require baseclass';
'require fs';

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

return baseclass.extend({
	title: _('5G / 4G Cellular Status'),

	load: function() {
		return fs.read('/tmp/cellular_status.json').then(function(raw) {
			try { return JSON.parse(raw || '{}'); }
			catch (e) { return {}; }
		}, function() {
			return {};
		});
	},

	render: function(info) {
		if (!info || (!info.apn && !info.carrier && !info.wan_dev && !info.erat_raw))
			return E('em', _('Waiting for /tmp/cellular_status.json (updated by odu_watchdog)'));

		var cells = parseServingCells(info.edmfapp_6_3 || '');
		var cellStr = cells.length
			? cells.map(function(c, idx) {
				return '%s: %s (PCI %d · ARFCN %d)'.format(idx === 0 ? 'PCC' : 'SCC ' + idx, c.bandLabel, c.pci, c.arfcn);
			}).join(' | ')
			: (info.wan_dev ? _('Registered (no active cell string)') : _('Searching / Not registered'));

		var rows = [
			[_('Carrier & RAT'), '%s (%s)'.format(info.carrier || 'Searching / Unregistered', info.rat || '-')],
			[_('APN & WAN Device'), '%s (%s)'.format(info.apn || '-', info.wan_dev || '-')],
			[_('WAN IPv4 / IPv6'), '%s / %s'.format(info.ipv4 || '-', info.ipv6 || '-')],
			[_('Serving Cell(s)'), cellStr],
			[_('RSSI (CSQ)'), (info.rssi_dbm != null) ? ('%s dBm'.format(info.rssi_dbm)) : '-'],
			[_('SS-RSRP'), (info.rsrp_dbm != null) ? ('%s dBm'.format(info.rsrp_dbm)) : '-'],
			[_('SS-RSRQ'), (info.rsrq_db != null) ? ('%s dB'.format(info.rsrq_db)) : '-']
		];

		// Keep SINR strictly 5G-only; never invent a value on 4G LTE
		if (info.sinr_db != null)
			rows.push([_('SS-SINR'), '%s dB'.format(info.sinr_db)]);

		var table = E('table', { 'class': 'table' });
		for (var i = 0; i < rows.length; i++) {
			table.appendChild(E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td left', 'width': '33%' }, rows[i][0]),
				E('td', { 'class': 'td left' }, rows[i][1])
			]));
		}
		return table;
	}
});
