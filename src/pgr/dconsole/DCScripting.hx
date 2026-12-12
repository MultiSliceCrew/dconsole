package pgr.dconsole;

import pgr.dconsole.DConsole.SCKey;

typedef DCTask = {
	id:Int,
	command:String,
	interval:Float,
	repeat:Bool,
	runs:Int,
	timer:Null<haxe.Timer>,
}

typedef DCBind = {
	key:SCKey,
	name:String,
	command:String,
}

class DCScripting {

	public static inline var MAX_ALIAS_DEPTH:Int = 8;

	public var aliases(default, null):Map<String, String> = new Map();
	public var binds(default, null):Array<DCBind> = [];
	public var tasks(default, null):Map<Int, DCTask> = new Map();

	var console:DConsole;
	var nextTaskId:Int = 1;
	var depth:Int = 0;

	public function new(console:DConsole) {
		this.console = console;
	}

	public function register(commands:DCCommands) {
		commands.registerCommand(commandAlias, "alias", "", "Creates a command alias", "ALIAS name command... ($1..$9 and $* are replaced by arguments)\nALIAS name shows it, ALIAS lists all");
		commands.registerCommand(commandUnalias, "unalias", "", "Removes a command alias", "UNALIAS name | ALL");
		commands.registerCommand(commandRepeat, "repeat", "", "Runs a command several times", "REPEAT count command...");
		commands.registerCommand(commandEvery, "every", "", "Runs a command on an interval", "EVERY seconds command...");
		commands.registerCommand(commandAfter, "after", "", "Runs a command after a delay", "AFTER seconds command...");
		commands.registerCommand(commandTasks, "tasks", "", "Lists scheduled commands");
		commands.registerCommand(commandStop, "stop", "", "Stops scheduled commands", "STOP id | ALL");
		commands.registerCommand(commandBind, "bind", "", "Binds a key to a command", "BIND key command... (key examples: F5, K, CTRL+SHIFT+R)\nBIND lists all binds");
		commands.registerCommand(commandUnbind, "unbind", "", "Removes a key bind", "UNBIND key | ALL");
		commands.registerCommand(commandGrep, "grep", "", "Searches the log", "GREP text [max]");
		commands.registerCommand(commandExec, "exec", "", "Runs commands from a script file", "EXEC path (one command per line, lines starting with # or // are ignored)");
	}

	public function evaluate(input:String) {
		var trimmed = StringTools.trim(input);
		if (trimmed.length == 0) {
			return;
		}
		if (console.tools != null && console.tools.runPipe(trimmed)) {
			return;
		}
		var parts = splitChain(trimmed);
		if (parts.length > 1 && isCommandLine(parts[0])) {
			for (part in parts) {
				evaluate(part);
			}
			return;
		}
		var args = DCCommands.splitArgs(trimmed);
		var name = args.length > 0 ? args[0].toLowerCase() : "";
		if (aliases.exists(name)) {
			if (depth >= MAX_ALIAS_DEPTH) {
				console.logError("alias " + name + ": too deep");
				return;
			}
			depth++;
			try {
				evaluate(expandAlias(aliases.get(name), args.slice(1)));
			} catch (e:Dynamic) {
				depth--;
				throw e;
			}
			depth--;
			return;
		}
		console.commands.evaluateSingle(trimmed);
	}

	public function isCommandLine(line:String):Bool {
		var args = DCCommands.splitArgs(line);
		if (args.length == 0) {
			return false;
		}
		var name = args[0].toLowerCase();
		if (aliases.exists(name)) {
			return true;
		}
		for (command in console.commands.commandsMap) {
			if (command.alias == name || command.shortcut == name) {
				return true;
			}
		}
		return false;
	}

	public static function splitChain(input:String):Array<String> {
		var result:Array<String> = [];
		var current = new StringBuf();
		var quote = 0;
		var nesting = 0;
		for (i in 0...input.length) {
			var c = input.charCodeAt(i);
			if (quote != 0) {
				if (c == quote) quote = 0;
				current.addChar(c);
				continue;
			}
			switch (c) {
				case '"'.code | "'".code:
					quote = c;
				case '('.code | '['.code | '{'.code:
					nesting++;
				case ')'.code | ']'.code | '}'.code:
					nesting--;
				case ';'.code if (nesting <= 0):
					var part = StringTools.trim(current.toString());
					if (part.length > 0) result.push(part);
					current = new StringBuf();
					continue;
				default:
			}
			current.addChar(c);
		}
		var last = StringTools.trim(current.toString());
		if (last.length > 0) result.push(last);
		return result;
	}

	public static function expandAlias(body:String, args:Array<String>):String {
		var used = false;
		var result = new StringBuf();
		var i = 0;
		while (i < body.length) {
			var c = body.charCodeAt(i);
			if (c == '$'.code && i + 1 < body.length) {
				var next = body.charCodeAt(i + 1);
				if (next == '*'.code) {
					result.add(args.join(" "));
					used = true;
					i += 2;
					continue;
				}
				if (next >= '1'.code && next <= '9'.code) {
					var index = next - '1'.code;
					result.add(index < args.length ? args[index] : "");
					used = true;
					i += 2;
					continue;
				}
			}
			result.addChar(c);
			i++;
		}
		var text = result.toString();
		if (!used && args.length > 0) {
			text += " " + args.join(" ");
		}
		return text;
	}

	public function setAlias(name:String, command:String) {
		aliases.set(name.toLowerCase(), command);
		save();
	}

	public function removeAlias(name:String):Bool {
		var removed = aliases.remove(name.toLowerCase());
		save();
		return removed;
	}

	public function schedule(command:String, seconds:Float, repeat:Bool):Int {
		var task:DCTask = {id: nextTaskId++, command: command, interval: seconds, repeat: repeat, runs: 0, timer: null};
		var timer = new haxe.Timer(Std.int(Math.max(1, seconds * 1000)));
		timer.run = function() {
			task.runs++;
			if (!task.repeat) {
				stopTask(task.id);
			}
			try {
				evaluate(task.command);
			} catch (e:Dynamic) {
				console.logError("task " + task.id + ": " + console.commands.formatError(e));
				stopTask(task.id);
			}
		};
		task.timer = timer;
		tasks.set(task.id, task);
		return task.id;
	}

	public function stopTask(id:Int):Bool {
		var task = tasks.get(id);
		if (task == null) {
			return false;
		}
		if (task.timer != null) {
			task.timer.stop();
		}
		tasks.remove(id);
		return true;
	}

	public function stopAllTasks() {
		for (id in [for (key in tasks.keys()) key]) {
			stopTask(id);
		}
	}

	public function bind(keyName:String, command:String):Bool {
		var key = parseKey(keyName);
		if (key == null) {
			return false;
		}
		unbind(keyName);
		binds.push({key: key, name: keyName.toUpperCase(), command: command});
		save();
		return true;
	}

	public function unbind(keyName:String):Bool {
		var key = parseKey(keyName);
		if (key == null) {
			return false;
		}
		var before = binds.length;
		binds = binds.filter(b -> !sameKey(b.key, key));
		save();
		return binds.length != before;
	}

	public function handleKey(keyCode:Int, ctrlKey:Bool, shiftKey:Bool, altKey:Bool):Bool {
		var handled = false;
		for (b in binds.copy()) {
			if (b.key.keycode == keyCode && b.key.ctrlKey == ctrlKey && b.key.shiftKey == shiftKey && b.key.altKey == altKey) {
				handled = true;
				try {
					evaluate(b.command);
				} catch (e:Dynamic) {
					console.logError("bind " + b.name + ": " + console.commands.formatError(e));
				}
			}
		}
		return handled;
	}

	public static function parseKey(text:String):Null<SCKey> {
		var key:SCKey = {altKey: false, ctrlKey: false, shiftKey: false, keycode: -1};
		for (part in text.toUpperCase().split("+")) {
			part = StringTools.trim(part);
			switch (part) {
				case "CTRL" | "CONTROL" | "CMD": key.ctrlKey = true;
				case "SHIFT": key.shiftKey = true;
				case "ALT": key.altKey = true;
				default:
					var code = keyCode(part);
					if (code < 0) return null;
					key.keycode = code;
			}
		}
		return key.keycode < 0 ? null : key;
	}

	public static function keyCode(name:String):Int {
		if (name.length == 1) {
			var c = name.charCodeAt(0);
			if ((c >= 'A'.code && c <= 'Z'.code) || (c >= '0'.code && c <= '9'.code)) {
				return c;
			}
		}
		if (name.length >= 2 && name.charAt(0) == "F") {
			var n = Std.parseInt(name.substr(1));
			if (n != null && n >= 1 && n <= 15) {
				return 111 + n;
			}
		}
		if (StringTools.startsWith(name, "NUMPAD") && name.length == 7) {
			var n = Std.parseInt(name.substr(6));
			if (n != null) return 96 + n;
		}
		return switch (name) {
			case "SPACE": 32;
			case "ENTER" | "RETURN": 13;
			case "ESCAPE" | "ESC": 27;
			case "BACKSPACE": 8;
			case "INSERT": 45;
			case "DELETE": 46;
			case "HOME": 36;
			case "END": 35;
			case "PAGEUP": 33;
			case "PAGEDOWN": 34;
			case "LEFT": 37;
			case "UP": 38;
			case "RIGHT": 39;
			case "DOWN": 40;
			case "MINUS": 189;
			case "EQUAL" | "PLUS": 187;
			case "COMMA": 188;
			case "PERIOD": 190;
			case "SLASH": 191;
			case "BACKQUOTE" | "GRAVE": 192;
			default: -1;
		}
	}

	static function sameKey(a:SCKey, b:SCKey):Bool {
		return a.keycode == b.keycode && a.ctrlKey == b.ctrlKey && a.shiftKey == b.shiftKey && a.altKey == b.altKey;
	}

	public function runScript(source:String):Int {
		var count = 0;
		for (raw in source.split("\n")) {
			var line = StringTools.trim(StringTools.replace(raw, "\r", ""));
			if (line.length == 0 || StringTools.startsWith(line, "#") || StringTools.startsWith(line, "//")) {
				continue;
			}
			evaluate(line);
			count++;
		}
		return count;
	}

	public function load(key:Null<String>) {
		#if openfl
		if (key == null) return;
		try {
			var data:Dynamic = openfl.net.SharedObject.getLocal(key).data;
			var storedAliases:Dynamic = data.aliases;
			if (storedAliases != null) {
				for (name in Reflect.fields(storedAliases)) {
					aliases.set(name, Std.string(Reflect.field(storedAliases, name)));
				}
			}
			var storedBinds:Dynamic = data.binds;
			if (Std.isOfType(storedBinds, Array)) {
				for (item in (storedBinds : Array<Dynamic>)) {
					var key = parseKey(Std.string(item.name));
					if (key != null) binds.push({key: key, name: Std.string(item.name), command: Std.string(item.command)});
				}
			}
		} catch (e:Dynamic) {}
		#end
	}

	function save() {
		#if openfl
		var key = console.historyKey;
		if (key == null) return;
		try {
			var so = openfl.net.SharedObject.getLocal(key);
			var storedAliases:Dynamic = {};
			for (name in aliases.keys()) Reflect.setField(storedAliases, name, aliases.get(name));
			so.data.aliases = storedAliases;
			so.data.binds = [for (b in binds) {name: b.name, command: b.command}];
			so.flush();
		} catch (e:Dynamic) {}
		#end
	}

	function commandAlias(args:Array<String>) {
		if (args.length == 0) {
			var names = [for (name in aliases.keys()) name];
			if (names.length == 0) {
				console.logInfo("no aliases");
				return;
			}
			names.sort((a, b) -> a < b ? -1 : 1);
			for (name in names) console.log(name + " = " + aliases.get(name));
			return;
		}
		var name = args[0].toLowerCase();
		if (args.length == 1) {
			console.log(aliases.exists(name) ? name + " = " + aliases.get(name) : "alias " + name + " not found");
			return;
		}
		for (command in console.commands.commandsMap) {
			if (command.alias == name || command.shortcut == name) {
				console.logError("alias " + name + " would hide a command");
				return;
			}
		}
		setAlias(name, args.slice(1).join(" "));
		console.logConfirmation("alias " + name + " = " + aliases.get(name));
	}

	function commandUnalias(args:Array<String>) {
		if (args.length == 0) {
			console.logWarning("UNALIAS name | ALL");
			return;
		}
		if (args[0].toLowerCase() == "all") {
			aliases.clear();
			save();
			console.logConfirmation("aliases cleared");
			return;
		}
		removeAlias(args[0]) ? console.logConfirmation("alias removed") : console.logWarning("alias " + args[0] + " not found");
	}

	function commandRepeat(args:Array<String>) {
		var count = args.length > 1 ? Std.parseInt(args[0]) : null;
		if (count == null || count <= 0) {
			console.logWarning("REPEAT count command...");
			return;
		}
		var command = args.slice(1).join(" ");
		for (_ in 0...Std.int(Math.min(count, 1000))) evaluate(command);
	}

	function commandEvery(args:Array<String>) {
		scheduleFromArgs(args, true);
	}

	function commandAfter(args:Array<String>) {
		scheduleFromArgs(args, false);
	}

	function scheduleFromArgs(args:Array<String>, repeat:Bool) {
		var seconds = args.length > 1 ? Std.parseFloat(args[0]) : Math.NaN;
		if (Math.isNaN(seconds) || seconds <= 0) {
			console.logWarning((repeat ? "EVERY" : "AFTER") + " seconds command...");
			return;
		}
		var id = schedule(args.slice(1).join(" "), seconds, repeat);
		console.logConfirmation("task " + id + " scheduled");
	}

	function commandTasks(args:Array<String>) {
		var ids = [for (id in tasks.keys()) id];
		if (ids.length == 0) {
			console.logInfo("no tasks");
			return;
		}
		ids.sort((a, b) -> a - b);
		for (id in ids) {
			var task = tasks.get(id);
			console.log(id + ". " + (task.repeat ? "every " : "after ") + task.interval + "s (" + task.runs + " runs): " + task.command);
		}
	}

	function commandStop(args:Array<String>) {
		if (args.length == 0 || args[0].toLowerCase() == "all") {
			stopAllTasks();
			console.logConfirmation("tasks stopped");
			return;
		}
		var id = Std.parseInt(args[0]);
		id != null && stopTask(id) ? console.logConfirmation("task " + id + " stopped") : console.logWarning("task " + args[0] + " not found");
	}

	function commandBind(args:Array<String>) {
		if (args.length == 0) {
			if (binds.length == 0) {
				console.logInfo("no binds");
				return;
			}
			for (b in binds) console.log(b.name + " = " + b.command);
			return;
		}
		if (args.length == 1) {
			console.logWarning("BIND key command...");
			return;
		}
		bind(args[0], args.slice(1).join(" ")) ? console.logConfirmation(args[0].toUpperCase() + " bound") : console.logError("unknown key " + args[0]);
	}

	function commandUnbind(args:Array<String>) {
		if (args.length == 0) {
			console.logWarning("UNBIND key | ALL");
			return;
		}
		if (args[0].toLowerCase() == "all") {
			binds = [];
			save();
			console.logConfirmation("binds cleared");
			return;
		}
		unbind(args[0]) ? console.logConfirmation(args[0].toUpperCase() + " unbound") : console.logWarning("no bind for " + args[0]);
	}

	function commandGrep(args:Array<String>) {
		if (args.length == 0) {
			console.logWarning("GREP text [max]");
			return;
		}
		var max = args.length > 1 ? Std.parseInt(args[args.length - 1]) : null;
		var words = max != null ? args.slice(0, args.length - 1) : args;
		var needle = words.join(" ").toLowerCase();
		var limit = max != null ? max : 50;
		var found:Array<String> = [];
		for (entry in console.entries) {
			if (StringTools.startsWith(entry.text, "> grep")) continue;
			if (entry.text.toLowerCase().indexOf(needle) >= 0) found.push(entry.text);
		}
		if (found.length == 0) {
			console.logInfo("no matches");
			return;
		}
		var start = Std.int(Math.max(0, found.length - limit));
		for (i in start...found.length) console.log(found[i]);
		console.logInfo(found.length + " matches");
	}

	function commandExec(args:Array<String>) {
		if (args.length == 0) {
			console.logWarning("EXEC path");
			return;
		}
		var path = args.join(" ");
		var source:Null<String> = null;
		#if sys
		if (sys.FileSystem.exists(path)) source = sys.io.File.getContent(path);
		#end
		#if lime
		if (source == null && lime.utils.Assets.exists(path)) source = lime.utils.Assets.getText(path);
		#end
		if (source == null) {
			console.logError("script " + path + " not found");
			return;
		}
		console.logInfo("ran " + runScript(source) + " commands from " + path);
	}

	public function destroy() {
		stopAllTasks();
	}
}
