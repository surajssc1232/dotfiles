pragma Singleton

import QtQuick
import Quickshell

// Unit conversion for the launcher: "10 km in miles", "72f to c", "2 GiB as MB".
Singleton {
	id: root

	// What each family is measured in, and how many of it each unit holds.
	readonly property var families: [
		["m", 1, "m metre metres meter meters", 0.001, "mm millimetre millimetres millimeter millimeters",
			0.01, "cm centimetre centimetres centimeter centimeters", 1000, "km kilometre kilometres kilometer kilometers",
			0.0254, "in inch inches", 0.3048, "ft foot feet", 0.9144, "yd yard yards", 1609.344, "mi mile miles",
			1852, "nmi"],
		["g", 1, "g gram grams", 0.001, "mg", 1000, "kg kilo kilos kilogram kilograms", 1e6, "tonne tonnes",
			28.349523125, "oz ounce ounces", 453.59237, "lb lbs pound pounds", 6350.29318, "st stone"],
		["l", 1, "l litre litres liter liters", 0.001, "ml", 0.01, "cl", 3.785411784, "gal gallon gallons",
			0.473176473, "pt pint pints", 0.2365882365, "cup cups", 0.0295735295625, "floz",
			0.01478676478, "tbsp", 0.00492892159, "tsp"],
		["s", 1, "s sec secs second seconds", 0.001, "ms", 60, "min mins minute minutes",
			3600, "h hr hrs hour hours", 86400, "d day days", 604800, "wk week weeks", 31557600, "yr year years"],
		["m/s", 1, "m/s mps", 1 / 3.6, "km/h kmh kph", 0.44704, "mph", 0.514444444, "kn knot knots"],
		["b", 1, "b byte bytes", 0.125, "bit bits", 1e3, "kb", 1e6, "mb", 1e9, "gb", 1e12, "tb",
			1024, "kib", 1048576, "mib", 1073741824, "gib", 1099511627776, "tib",
			125, "kbit", 125000, "mbit", 125000000, "gbit"],
		["m2", 1, "m2 sqm", 1e6, "km2", 1e4, "ha hectare hectares", 0.09290304, "ft2 sqft", 4046.8564224, "acre acres"],
		["j", 1, "j joule joules", 1000, "kj", 4184, "kcal", 3600, "wh", 3.6e6, "kwh"],
		["pa", 1, "pa", 1000, "kpa", 1e5, "bar", 6894.757293, "psi", 101325, "atm"]
	]

	readonly property var units: {
		const map = ({});
		for (const f of root.families)
			for (let i = 1; i < f.length; i += 2)
				for (const name of f[i + 1].split(" ")) map[name] = { family: f[0], size: f[i] };
		return map;
	}

	function temperature(name: string): string {
		return ({ c: "c", "°c": "c", celsius: "c", f: "f", "°f": "f", fahrenheit: "f", k: "k", kelvin: "k" })[name] ?? "";
	}

	// { value, unit }, or null when it is not a conversion.
	function convert(typed: string): var {
		const m = typed.trim().match(/^(-?[\d,]*\.?\d+)\s*([a-z°][a-z\/°]*2?)\s+(?:in|to|as)\s+([a-z°][a-z\/°]*2?)$/i);
		if (!m) return null;
		const amount = parseFloat(m[1].replace(/,/g, ""));
		const from = m[2].toLowerCase();
		const to = m[3].toLowerCase();

		const tf = root.temperature(from);
		const tt = root.temperature(to);
		if (tf && tt) {
			const c = tf === "c" ? amount : tf === "f" ? (amount - 32) / 1.8 : amount - 273.15;
			const out = tt === "c" ? c : tt === "f" ? c * 1.8 + 32 : c + 273.15;
			return { value: Math.round(out * 100) / 100, unit: tt === "k" ? "K" : "°" + tt.toUpperCase() };
		}

		const has = n => Object.prototype.hasOwnProperty.call(root.units, n);
		if (!has(from) || !has(to)) return null;
		const a = root.units[from];
		const b = root.units[to];
		if (a.family !== b.family) return null;
		return { value: parseFloat((amount * a.size / b.size).toPrecision(7)), unit: m[3] };
	}
}
