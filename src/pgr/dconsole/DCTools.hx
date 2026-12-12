package pgr.dconsole;

import pgr.dconsole.DConsole.LogEntry;

typedef DCSnapshot = {
	expression:String,
	values:Map<String, String>,
	time:Float,
}

/**
 * Pipes, snapshots and search for the console.
 *
 * Pipes send what a command or expression prints through filters: `inspect game | grep health | head 5`.
 * Filters: GREP [-v] text, HEAD n, TAIL n, COUNT, SORT, UNIQ.
 */
class DCTools {

	public static var maxSnapshotFields:Int = 400;

	public var snapshots(default, null):Map<String, DCSnapshot> = new Map();

	var console:DConsole;

	static final FILTERS:Array<String> = ["grep", "head", "tail", "count", "sort", "uniq"];

	public function new(console:DConsole) {
		this.console = console;
	}

	public function register(commands:DCCommands) {
		commands.registerCommand(commandSnapshot, "snapshot", "snap", "Saves the fields of an expression to compare later", "SNAPSHOT name expression\nSNAPSHOT lists the saved snapshots, SNAPSHOT CLEAR removes them");
		commands.registerCommand(commandDiff, "diff", "", "Shows which fields changed since a snapshot", "DIFF name [UPDATE] (UPDATE saves the new values)");
		commands.registerCommand(commandFind, "find", "", "Searches field names in the registered objects and classes", "FIND text [max]");
		commands.registerCommand(commandMark, "mark", "", "Adds a marker line to the log", "MARK [label]");
		commands.registerCommand(commandSince, "since", "", "Shows the log since the last marker", "SINCE [label]");
	}

	/**
	 * Runs `input` as a pipe when it has a filter after a `|`. Returns false when it is not a pipe.
	 */
	public function runPipe(input:String):Bool {
		if (DCScripting.splitChain(input).length > 1) {
			return false;
		}
		var stages = splitPipe(input);
		if (stages.length < 2) {
			return false;
		}
		for (i in 1...stages.length) {
			var name = DCCommands.splitArgs(stages[i]).shift();
			if (name == null || FILTERS.indexOf(name.toLowerCase()) < 0) {
				return false;
			}
		}

		console.beginCapture();
		try {
			console.scripting.evaluate(stages[0]);
		} catch (e:Dynamic) {
			console.endCapture();
			throw e;
		}
		var lines:Array<LogEntry> = [];
		for (entry in console.endCapture()) {
			var parts = entry.text.split("\n");
			for (part in parts) {
				if (StringTools.trim(part).length == 0) continue;
				lines.push({text: part, color: entry.color, level: entry.level, time: entry.time});
			}
		}

		for (i in 1...stages.length) {
			lines = applyFilter(lines, DCCommands.splitArgs(stages[i]));
		}
		for (line in lines) {
			console.log(line.text, line.color);
		}
		return true;
	}

	function applyFilter(lines:Array<LogEntry>, args:Array<String>):Array<LogEntry> {
		var name = args.shift().toLowerCase();
		switch (name) {
			case "grep":
				var invert = args.length > 0 && args[0] == "-v";
				if (invert) args.shift();
				var needle = args.join(" ").toLowerCase();
				return lines.filter(line -> (line.text.toLowerCase().indexOf(needle) >= 0) != invert);
			case "head":
				var count = args.length > 0 ? Std.parseInt(args[0]) : 10;
				return lines.slice(0, count == null ? 10 : count);
			case "tail":
				var count = args.length > 0 ? Std.parseInt(args[0]) : 10;
				var n = count == null ? 10 : count;
				return lines.slice(Std.int(Math.max(0, lines.length - n)));
			case "count":
				return [{text: Std.string(lines.length), color: DCThemes.current.LOG_INF, level: "info", time: haxe.Timer.stamp()}];
			case "sort":
				var sorted = lines.copy();
				sorted.sort((a, b) -> a.text.toLowerCase() < b.text.toLowerCase() ? -1 : (a.text.toLowerCase() > b.text.toLowerCase() ? 1 : 0));
				return sorted;
			case "uniq":
				var seen = new Map<String, Bool>();
				var result:Array<LogEntry> = [];
				for (line in lines) {
					if (seen.exists(line.text)) continue;
					seen.set(line.text, true);
					result.push(line);
				}
				return result;
			default:
				return lines;
		}
	}

	/**
	 * Splits on single `|` outside quotes and brackets, keeping `||`.
	 */
	public static function splitPipe(input:String):Array<String> {
		var result:Array<String> = [];
		var current = new StringBuf();
		var quote = 0;
		var nesting = 0;
		var i = 0;
		while (i < input.length) {
			var c = input.charCodeAt(i);
			if (quote != 0) {
				if (c == quote) quote = 0;
				current.addChar(c);
				i++;
				continue;
			}
			switch (c) {
				case '"'.code | "'".code:
					quote = c;
				case '('.code | '['.code | '{'.code:
					nesting++;
				case ')'.code | ']'.code | '}'.code:
					nesting--;
				case '|'.code if (nesting <= 0):
					if (i + 1 < input.length && input.charCodeAt(i + 1) == '|'.code) {
						current.add("||");
						i += 2;
						continue;
					}
					result.push(StringTools.trim(current.toString()));
					current = new StringBuf();
					i++;
					continue;
				default:
			}
			current.addChar(c);
			i++;
		}
		result.push(StringTools.trim(current.toString()));
		return result.filter(part -> part.length > 0);
	}

	function commandSnapshot(args:Array<String>) {
		if (args.length == 0) {
			var names = [for (name in snapshots.keys()) name];
			names.sort((a, b) -> a < b ? -1 : 1);
			console.logInfo(names.length == 0 ? "no snapshots" : [for (name in names) name + ": " + snapshots.get(name).expression].join("\n"));
			return;
		}
		if (args.length == 1 && args[0].toLowerCase() == "clear") {
			snapshots = new Map();
			console.logConfirmation("snapshots cleared");
			return;
		}
		if (args.length < 2) {
			console.logWarning("SNAPSHOT name expression");
			return;
		}
		var name = args.shift();
		var expression = args.join(" ");
		var values = capture(console.commands.run(expression));
		snapshots.set(name, {expression: expression, values: values, time: haxe.Timer.stamp()});
		console.logConfirmation("saved " + Lambda.count(values) + " fields as " + name);
	}

	function commandDiff(args:Array<String>) {
		if (args.length == 0) {
			console.logWarning("DIFF name [UPDATE]");
			return;
		}
		var snapshot = snapshots.get(args[0]);
		if (snapshot == null) {
			console.logError("no snapshot named " + args[0]);
			return;
		}
		var now = capture(console.commands.run(snapshot.expression));
		var changes:Array<String> = [];
		var keys = [for (key in now.keys()) key];
		for (key in snapshot.values.keys()) if (!now.exists(key)) keys.push(key);
		keys.sort((a, b) -> a < b ? -1 : 1);
		for (key in keys) {
			var before = snapshot.values.get(key);
			var after = now.get(key);
			if (before == after) continue;
			if (before == null) changes.push("+ " + key + " = " + after);
			else if (after == null) changes.push("- " + key);
			else changes.push("  " + key + ": " + before + " -> " + after);
		}
		var seconds = Math.round((haxe.Timer.stamp() - snapshot.time) * 10) / 10;
		console.logInfo(changes.length == 0 ? "nothing changed in " + seconds + "s" : changes.length + " changes in " + seconds + "s\n" + changes.join("\n"));
		if (args.length > 1 && args[1].toLowerCase() == "update") {
			snapshot.values = now;
			snapshot.time = haxe.Timer.stamp();
		}
	}

	function capture(value:Dynamic):Map<String, String> {
		var result = new Map<String, String>();
		if (value == null) return result;
		var count = 0;
		for (field in hscript.Inspect.fieldsOf(value)) {
			if (count >= maxSnapshotFields) break;
			var fieldValue:Dynamic = null;
			try {
				fieldValue = Reflect.getProperty(value, field);
			} catch (e:Dynamic) {
				continue;
			}
			if (Reflect.isFunction(fieldValue)) continue;
			var text = shortText(fieldValue);
			result.set(field, text);
			count++;
		}
		return result;
	}

	static function shortText(value:Dynamic):String {
		if (value == null) return "null";
		if (Std.isOfType(value, Float) || Std.isOfType(value, Int) || Std.isOfType(value, Bool) || Std.isOfType(value, String)) {
			var text = Std.string(value);
			return text.length > 60 ? text.substr(0, 57) + "..." : text;
		}
		if (Std.isOfType(value, Array)) return "[" + (value : Array<Dynamic>).length + " items]";
		return hscript.Inspect.typeName(value);
	}

	function commandFind(args:Array<String>) {
		if (args.length == 0) {
			console.logWarning("FIND text [max]");
			return;
		}
		var max = args.length > 1 ? Std.parseInt(args[args.length - 1]) : null;
		var words = max != null ? args.slice(0, args.length - 1) : args;
		var needle = words.join(" ").toLowerCase();
		var limit = max != null ? max : 60;
		var found:Array<String> = [];
		var commands = console.commands;
		for (alias => object in commands.objectsMap) {
			for (field in hscript.Inspect.fieldsOf(object)) if (field.toLowerCase().indexOf(needle) >= 0) found.push(alias + "." + field);
		}
		for (alias => cls in commands.classMap) {
			for (field in Type.getClassFields(cls)) if (field.toLowerCase().indexOf(needle) >= 0) found.push(alias + "." + field);
		}
		for (alias in commands.functionsMap.keys()) if (alias.toLowerCase().indexOf(needle) >= 0) found.push(alias + "()");
		for (command in commands.commandsMap) if (command.alias.indexOf(needle) >= 0) found.push(command.alias.toUpperCase());
		if (found.length == 0) {
			console.logInfo("nothing found");
			return;
		}
		found.sort((a, b) -> a.length == b.length ? (a < b ? -1 : 1) : a.length - b.length);
		var shown = found.slice(0, limit);
		console.logInfo(shown.join("  ") + (found.length > limit ? "\n" + found.length + " results, " + limit + " shown" : ""));
	}

	static inline var MARK_PREFIX:String = "---- mark";

	function commandMark(args:Array<String>) {
		var label = args.join(" ");
		console.logWarning(MARK_PREFIX + (label.length > 0 ? " " + label : "") + " ----");
	}

	function commandSince(args:Array<String>) {
		var label = args.join(" ");
		var entries = console.entries;
		var start = -1;
		var i = entries.length - 1;
		while (i >= 0) {
			var text = entries[i].text;
			if (StringTools.startsWith(text, MARK_PREFIX) && (label.length == 0 || text.indexOf(label) >= 0)) {
				start = i;
				break;
			}
			i--;
		}
		if (start < 0) {
			console.logInfo("no marker" + (label.length > 0 ? " named " + label : ""));
			return;
		}
		var lines = [for (j in start + 1...entries.length) entries[j]].filter(entry -> !StringTools.startsWith(entry.text, "> since"));
		var count = lines.length;
		for (entry in lines) console.log(entry.text, entry.color);
		console.logInfo(count + " lines since the marker");
	}
}
