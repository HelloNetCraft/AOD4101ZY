'use strict';
'require baseclass';
'require fs';

var prevStat = null;

function parseProcStat(raw) {
	var res = {};
	var lines = (raw || '').split('\n');
	for (var i = 0; i < lines.length; i++) {
		var m = lines[i].match(/^(cpu\d*)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)/);
		if (!m) continue;
		var user = parseInt(m[2], 10) || 0;
		var nice = parseInt(m[3], 10) || 0;
		var sys = parseInt(m[4], 10) || 0;
		var idle = parseInt(m[5], 10) || 0;
		var iow = parseInt(m[6], 10) || 0;
		var irq = parseInt(m[7], 10) || 0;
		var sirq = parseInt(m[8], 10) || 0;
		var total = user + nice + sys + idle + iow + irq + sirq;
		res[m[1]] = { idle: idle + iow, total: total };
	}
	return res;
}

function progressbar(pct, label) {
	return E('div', { 'class': 'cbi-progressbar', 'title': label },
		E('div', { 'style': 'width:%.1f%%'.format(pct) }));
}

return baseclass.extend({
	title: _('CPU Load'),

	load: function() {
		return fs.read('/proc/stat').then(function(first) {
			if (prevStat)
				return { prev: prevStat, curr: parseProcStat(first) };
			return new Promise(function(resolve) {
				setTimeout(function() {
					fs.read('/proc/stat').then(function(second) {
						resolve({ prev: parseProcStat(first), curr: parseProcStat(second) });
					}, function() {
						resolve({ prev: parseProcStat(first), curr: parseProcStat(first) });
					});
				}, 250);
			});
		}, function() {
			return null;
		});
	},

	render: function(data) {
		if (!data || !data.curr || !data.curr.cpu)
			return E('em', _('Unable to read /proc/stat'));

		prevStat = data.curr;
		var keys = Object.keys(data.curr).sort();
		var table = E('table', { 'class': 'table' });

		for (var i = 0; i < keys.length; i++) {
			var k = keys[i];
			var c = data.curr[k];
			var p = data.prev[k] || c;
			var dt = c.total - p.total;
			var di = c.idle - p.idle;
			var pct = dt > 0 ? Math.max(0, Math.min(100, ((dt - di) * 100.0) / dt)) : 0;
			var label = (k === 'cpu') ? _('Total CPU') : _('Core %s').format(k.replace('cpu', ''));

			table.appendChild(E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td left', 'width': '33%' }, label),
				E('td', { 'class': 'td left' }, progressbar(pct, '%.1f%%'.format(pct)))
			]));
		}
		return table;
	}
});
