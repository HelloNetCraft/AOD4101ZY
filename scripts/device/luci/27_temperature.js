'use strict';
'require baseclass';
'require fs';

function tempColor(c) {
	if (c >= 80) return '#d9534f';
	if (c >= 65) return '#f0ad4e';
	return '#5cb85c';
}

return baseclass.extend({
	title: _('Thermal Sensors'),

	load: function() {
		return fs.exec('/usr/bin/mipc_wan_cli', ['--at_cmd=AT+QTEMP']).then(function(res) {
			return (res && res.code === 0) ? (res.stdout || '') : '';
		}, function() {
			return '';
		});
	},

	render: function(raw) {
		var rows = [];
		var lines = (raw || '').split('\n');
		for (var i = 0; i < lines.length; i++) {
			var m = lines[i].match(/\+QTEMP:\s*"([^"]+)"\s*,\s*"([^"]+)"/);
			if (m) {
				var val = parseFloat(m[2]);
				rows.push({ name: m[1], temp: isNaN(val) ? m[2] : val });
			}
		}

		if (!rows.length)
			return E('em', _('Thermal sensor data unavailable'));

		var table = E('table', { 'class': 'table' });
		for (var j = 0; j < rows.length; j += 2) {
			var r1 = rows[j];
			var r2 = rows[j + 1];
			var cells = [
				E('td', { 'class': 'td left', 'width': '25%' }, r1.name),
				E('td', { 'class': 'td left', 'width': '25%' },
					E('strong', { 'style': 'color:' + tempColor(r1.temp) }, '%.1f °C'.format(r1.temp)))
			];
			if (r2) {
				cells.push(E('td', { 'class': 'td left', 'width': '25%' }, r2.name));
				cells.push(E('td', { 'class': 'td left', 'width': '25%' },
					E('strong', { 'style': 'color:' + tempColor(r2.temp) }, '%.1f °C'.format(r2.temp))));
			} else {
				cells.push(E('td', { 'class': 'td left', 'colspan': '2' }, ''));
			}
			table.appendChild(E('tr', { 'class': 'tr' }, cells));
		}
		return table;
	}
});
