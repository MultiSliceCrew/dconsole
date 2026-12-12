package pgr.dconsole;

#if js
import js.Lib;
#end
import pgr.dconsole.DCThemes.Theme;
import pgr.dconsole.input.DCInput;
import pgr.dconsole.input.DCEmptyInput;
import pgr.dconsole.ui.DCInterface;
import pgr.dconsole.ui.DCEmtpyInterface;


#if openfl
import pgr.dconsole.ui.DCOpenflInterface;
import pgr.dconsole.input.DCOpenflInput;
#end
#if kha
import pgr.dconsole.ui.DCKhaInterface;
import pgr.dconsole.input.DCKhaInput;
#end

typedef LogEntry = {
	text:String,
	color:Int,
	level:String,
	time:Float,
}

typedef SCKey = {
	altKey:Bool,
	ctrlKey:Bool,
	shiftKey:Bool,
	keycode:Int,
}

/**
 * DConsole is the main class of this lib, it should be instantiated only once
 * and then use its instance to control the console.
 *
 * Its recomended to use DC class as API for this lib.
 *
 * @author TiagoLr ( ~~~ProG4mr~~~ )
 */
class DConsole {

	/** Aligns console to bottom */
	static public var ALIGN_DOWN:String = "DOWN";
	/** Aligns console to top */
	static public var ALIGN_UP:String = "UP";

	private var _historyArray:Array<String>;
	private var _historyIndex:Int;
	public var input:DCInput;
	public var interfc:DCInterface;
	public var monitor:DCMonitor;
	public var profiler:DCProfiler;
	public var commands:DCCommands;
	public var scripting:DCScripting;
	public var tools:DCTools;
	var captures:Array<Array<LogEntry>> = [];

	/** console toggle key */
	public var consoleKey:SCKey;
	/** monitor toggle key */
	public var monitorKey:SCKey;
	/** profiler toggle key */
	public var profilerKey:SCKey;

	public var autocompleteKey:SCKey;

	public var enabled(default, null):Bool;
	public var visible(default, null):Bool;

	public var entries(default, null):Array<LogEntry> = [];
	public var maxEntries:Int = 1000;
	public var maxHistory:Int = 100;
	public var filter(default, null):String = "all";
	public var showTimestamps:Bool = false;
	public var historyKey(default, null):Null<String> = null;
	public var onShow:Null<Void->Void> = null;
	public var onHide:Null<Void->Void> = null;

	var logListeners:Array<LogEntry->Void> = [];
	var originalTrace:Null<Dynamic->?haxe.PosInfos->Void> = null;
	var lastCompletion:Array<String> = [];
	var completionIndex:Int = 0;
	var completionBase:String = "";
	var watches:Map<String, Void->Dynamic> = new Map();



	public function new(input:DCInput = null, interfc:DCInterface = null, theme:DCThemes.Theme = null) {

		if (input == null) {
			#if (openfl && !js)
			input = new DCOpenflInput();
			#else
			input = new DCEmptyInput();
			#end
		}

		if (interfc == null) {
			#if (openfl && !js)
			interfc = new DCOpenflInterface(33, "DOWN");
			#else
			interfc = new DCEmtpyInterface();
			#end
		}

		if (theme == null) {
			DCThemes.current = DCThemes.DARK;
		} else {
			DCThemes.current = theme;
		}

		// default key is tab
		setConsoleKey(9);
		// default key is ctrl + tab
		setMonitorKey(9, true);
		// default key is shift + tab
		setProfilerKey(9, false, true);
		setAutocompleteKey(9);

		// create monitor
		monitor = new DCMonitor(this);

		// create profiler
		profiler = new DCProfiler(this);

		// create input
		this.input = input;
		input.console = this;
		input.init();

		// create console interface
		this.interfc = interfc;
		interfc.console = this;
		interfc.init();

		commands = new DCCommands(this);

		clearHistory();

		enable();
		hideConsole();
		hideMonitor();
		hideProfiler();

		commands.registerCommand(commands.showHelp, "help", "", "Type HELP [command-name] for more info");
		commands.registerCommand(commands.showCommands, "commands", "", "Shows available commands", "Type HELP [command-name] for more info");
		commands.registerCommand(commands.listFunctions, "functions", "funcs", "Lists registered functions", "To call a function type functionName( args ), make sure the args type and number are correct");
		commands.registerCommand(commands.listObjects, "objects", "objs", "Lists registered objects", "To print an object field type object.field\nTo set and object field type object.field = value");
		commands.registerCommand(commands.listClasses, "classes", "", "Lists registered classes", "Registered classes can access their static fields and methods, eg: Math.abs(value), or Math.PI");
		commands.registerCommand(clearConsole, "clear", "", "Clears console view");
		commands.registerCommand(toggleMonitor, "monitor", "", "Toggles monitor on and off", "Monitor is used to track variable values in runtime\nCONTROL + CONSOLE_KEY (default TAB) also toggles monitor");
		commands.registerCommand(toggleProfiler, "profiler", "", "Toggles profiler on and off", "Profiler is used to profile app and view statistics like time elapsed and percentage in runtime\nSHIFT + CONSOLE_KEY (default TAB) also toggles profiler");
		commands.registerCommand(commandHistory, "history", "", "Lists the input history", "Type HISTORY [count] to show the latest entries, HISTORY CLEAR to erase it");
		commands.registerCommand(commandFilter, "filter", "", "Filters the log by level or text", "FILTER ALL | INFO | WARN | ERROR | OK | LOG | TEXT [words]");
		commands.registerCommand(commandInspect, "inspect", "", "Prints an expression with nested fields", "INSPECT expression [depth]");
		commands.registerCommand(commandFields, "fields", "", "Lists the fields of an expression", "FIELDS expression [prefix]");
		commands.registerCommand(commandType, "type", "", "Prints the type of an expression");
		commands.registerCommand(commandTime, "time", "", "Runs an expression and prints how long it took", "TIME expression [runs]");
		commands.registerCommand(commandWatch, "watch", "", "Shows an expression in the monitor", "WATCH expression [alias]");
		commands.registerCommand(commandUnwatch, "unwatch", "", "Removes a watched expression from the monitor", "UNWATCH alias | ALL");
		commands.registerCommand(commandVars, "vars", "", "Lists the script variables");
		commands.registerCommand(commandEcho, "echo", "", "Prints text");
		commands.registerCommand(commandTimeLimit, "timelimit", "", "Sets the time limit for expressions in seconds", "TIMELIMIT seconds (0 disables it)");
		commands.registerCommand(commandCopy, "copy", "", "Copies the log or the last result to the clipboard", "COPY [LOG | RESULT]");
		scripting = new DCScripting(this);
		scripting.register(commands);
		tools = new DCTools(this);
		tools.register(commands);
		#if sys
		commands.registerCommand(commandSave, "save", "", "Saves the log to a file", "SAVE path");
		#end
	}

	public function setAutocompleteKey(keyCode:Int, ctrlKey:Bool = false, shiftKey:Bool = false, altKey:Bool = false) {
		autocompleteKey = makeShorcutKey(keyCode, ctrlKey, shiftKey, altKey);
	}

	public function toggleConsole() {
		if (visible) {
			hideConsole();
		} else {
			showConsole();
		}
	}

	public function addLogListener(listener:LogEntry->Void) {
		if (logListeners.indexOf(listener) < 0) {
			logListeners.push(listener);
		}
	}

	public function removeLogListener(listener:LogEntry->Void) {
		logListeners.remove(listener);
	}

	public function captureTrace(enabled:Bool = true) {
		if (enabled) {
			if (originalTrace != null) {
				return;
			}
			originalTrace = haxe.Log.trace;
			var previous = originalTrace;
			haxe.Log.trace = function(value:Dynamic, ?infos:haxe.PosInfos) {
				previous(value, infos);
				var text = Std.string(value);
				if (infos != null) {
					text = infos.fileName + ":" + infos.lineNumber + ": " + text;
					if (infos.customParams != null) {
						text += " " + infos.customParams.join(" ");
					}
				}
				log(text);
			};
		} else if (originalTrace != null) {
			haxe.Log.trace = originalTrace;
			originalTrace = null;
		}
	}

	public function setFilter(value:String) {
		filter = value == null || value == "" ? "all" : value;
		interfc.clearConsole();
		for (entry in entries) {
			if (matchesFilter(entry)) {
				interfc.log(format(entry), entry.color);
			}
		}
	}

	public function exportLog(?onlyFiltered:Bool = false):String {
		var buf = new StringBuf();
		for (entry in entries) {
			if (onlyFiltered && !matchesFilter(entry)) {
				continue;
			}
			buf.add("[" + entry.level + "] " + entry.text + "\n");
		}
		return buf.toString();
	}

	public function setHistoryPersistence(key:Null<String>) {
		historyKey = key;
		if (key == null) {
			return;
		}
		scripting.load(key);
		#if openfl
		try {
			var save = openfl.net.SharedObject.getLocal(key);
			var stored:Dynamic = save.data.history;
			if (Std.isOfType(stored, Array)) {
				_historyArray = [for (item in (stored : Array<Dynamic>)) Std.string(item)];
			}
		} catch (e:Dynamic) {}
		#end
	}

	public function getHistory():Array<String> {
		return _historyArray.copy();
	}

	public function addWatch(alias:String, getter:Void->Dynamic) {
		removeWatch(alias);
		watches.set(alias, getter);
		monitor.addFunction(getter, alias);
	}

	public function removeWatch(alias:String):Bool {
		if (!watches.exists(alias)) {
			return false;
		}
		watches.remove(alias);
		monitor.removeField(alias);
		return true;
	}

	public function autocomplete() {
		var text = interfc.getInputTxt();
		if (text == null) {
			return;
		}
		if (lastCompletion.length > 1 && text == completionBase + lastCompletion[completionIndex]) {
			completionIndex = (completionIndex + 1) % lastCompletion.length;
			interfc.setInputTxt(completionBase + lastCompletion[completionIndex]);
			interfc.moveCarretToEnd();
			return;
		}
		var options = commands.complete(text);
		lastCompletion = options;
		completionIndex = 0;
		if (options.length == 0) {
			return;
		}
		var r = ~/([A-Za-z_][A-Za-z0-9_]*)$/;
		var partial = r.match(text) ? r.matched(1) : "";
		completionBase = text.substr(0, text.length - partial.length);
		if (options.length == 1) {
			interfc.setInputTxt(completionBase + options[0]);
		} else {
			var common = commonPrefix(options);
			if (common.length > partial.length) {
				interfc.setInputTxt(completionBase + common);
				lastCompletion = [];
			} else {
				logInfo(options.slice(0, 60).join("  ") + (options.length > 60 ? "  ..." : ""));
				interfc.setInputTxt(completionBase + options[0]);
			}
		}
		interfc.moveCarretToEnd();
	}

	static function commonPrefix(options:Array<String>):String {
		var prefix = options[0];
		for (option in options) {
			while (prefix.length > 0 && option.toLowerCase().indexOf(prefix.toLowerCase()) != 0) {
				prefix = prefix.substr(0, prefix.length - 1);
			}
		}
		return prefix;
	}

	function levelOf(color:Int):String {
		var theme = DCThemes.current;
		if (color == theme.LOG_ERR) return "error";
		if (color == theme.LOG_WAR) return "warn";
		if (color == theme.LOG_INF) return "info";
		if (color == theme.LOG_CON) return "ok";
		return "log";
	}

	function matchesFilter(entry:LogEntry):Bool {
		if (filter == "all") {
			return true;
		}
		if (StringTools.startsWith(filter, "text:")) {
			return entry.text.toLowerCase().indexOf(filter.substr(5).toLowerCase()) >= 0;
		}
		return entry.level == filter;
	}

	function format(entry:LogEntry):String {
		if (!showTimestamps) {
			return entry.text;
		}
		var seconds = entry.time;
		var minutes = Std.int(seconds / 60);
		var rest = Std.int(seconds % 60);
		return "[" + StringTools.lpad(Std.string(minutes), "0", 2) + ":" + StringTools.lpad(Std.string(rest), "0", 2) + "] " + entry.text;
	}

	function commandHistory(args:Array<String>) {
		if (args.length > 0 && args[0].toLowerCase() == "clear") {
			clearHistory();
			saveHistory();
			logConfirmation("history cleared");
			return;
		}
		var count = args.length > 0 ? Std.parseInt(args[0]) : 20;
		if (count == null || count <= 0) count = 20;
		var lines = [for (i in 0...Std.int(Math.min(count, _historyArray.length))) (i + 1) + ". " + _historyArray[i]];
		logInfo(lines.length == 0 ? "history is empty" : lines.join("\n"));
	}

	function commandFilter(args:Array<String>) {
		var mode = args.length > 0 ? args[0].toLowerCase() : "all";
		switch (mode) {
			case "text":
				setFilter("text:" + args.slice(1).join(" "));
			case "warning":
				setFilter("warn");
			case "err":
				setFilter("error");
			case "all", "info", "warn", "error", "ok", "log":
				setFilter(mode);
			default:
				logWarning("unknown filter " + mode);
		}
	}

	function expressionArgs(args:Array<String>, extra:Int):{code:String, rest:Array<String>} {
		var rest:Array<String> = [];
		var parts = args.copy();
		var i = 0;
		while (i < extra && parts.length > 1) {
			var last = parts[parts.length - 1];
			if (Std.parseInt(last) == null && !~/^[A-Za-z_]+$/.match(last)) break;
			rest.unshift(parts.pop());
			i++;
		}
		return {code: parts.join(" "), rest: rest};
	}

	function commandInspect(args:Array<String>) {
		var parsed = expressionArgs(args, 1);
		var depth = parsed.rest.length > 0 ? Std.parseInt(parsed.rest[0]) : 3;
		if (depth == null) {
			parsed.code += " " + parsed.rest.join(" ");
			depth = 3;
		}
		logConfirmation(hscript.Inspect.valueToString(commands.run(parsed.code), depth, 50));
	}

	function commandFields(args:Array<String>) {
		var parsed = expressionArgs(args, 1);
		var prefix = parsed.rest.length > 0 ? parsed.rest[0] : "";
		var target:Dynamic = null;
		try {
			target = commands.run(parsed.code);
		} catch (e:Dynamic) {
			target = commands.run(args.join(" "));
			prefix = "";
		}
		var fields = hscript.Inspect.complete(target, prefix);
		logInfo(fields.length == 0 ? "no fields" : fields.join("  "));
	}

	function commandType(args:Array<String>) {
		logInfo(hscript.Inspect.typeName(commands.run(args.join(" "))));
	}

	function commandTime(args:Array<String>) {
		var parsed = expressionArgs(args, 1);
		var runs = parsed.rest.length > 0 ? Std.parseInt(parsed.rest[0]) : 1;
		if (runs == null || runs < 1) runs = 1;
		var result:Dynamic = null;
		var start = haxe.Timer.stamp();
		for (_ in 0...runs) {
			result = commands.run(parsed.code);
		}
		var total = (haxe.Timer.stamp() - start) * 1000;
		var text = Math.round(total * 1000) / 1000 + "ms";
		if (runs > 1) text += " total, " + Math.round(total / runs * 1000) / 1000 + "ms per run";
		logInfo(text);
		if (result != null) logConfirmation(commands.describe(result));
	}

	function commandWatch(args:Array<String>) {
		if (args.length == 0) {
			logWarning("usage: watch expression [alias]");
			return;
		}
		var code = args.join(" ");
		var alias = code;
		if (args.length > 1 && ~/^[A-Za-z_][A-Za-z0-9_]*$/.match(args[args.length - 1])) {
			var withoutAlias = args.slice(0, args.length - 1).join(" ");
			try {
				commands.run(withoutAlias);
				code = withoutAlias;
				alias = args[args.length - 1];
			} catch (e:Dynamic) {}
		}
		commands.run(code);
		addWatch(alias, function() {
			try {
				return commands.describe(commands.run(code));
			} catch (e:Dynamic) {
				return "error: " + commands.formatError(e);
			}
		});
		if (!monitor.visible) showMonitor();
		logConfirmation("watching " + alias);
	}

	function commandUnwatch(args:Array<String>) {
		if (args.length == 0 || args[0].toLowerCase() == "all") {
			for (alias in [for (key in watches.keys()) key]) removeWatch(alias);
			logConfirmation("removed all watches");
			return;
		}
		var alias = args.join(" ");
		if (removeWatch(alias)) logConfirmation("removed " + alias);
		else logWarning(alias + " is not watched");
	}

	function commandVars(args:Array<String>) {
		var names = [for (key in commands.hScriptInterp.variables.keys()) key];
		names.sort(function(a, b) return a.toLowerCase() < b.toLowerCase() ? -1 : 1);
		logInfo(names.join("  "));
	}

	function commandEcho(args:Array<String>) {
		log(args.join(" "));
	}

	function commandTimeLimit(args:Array<String>) {
		if (args.length > 0) {
			var value = Std.parseFloat(args[0]);
			if (!Math.isNaN(value)) commands.hScriptInterp.timeLimit = Math.max(0, value);
		}
		logInfo("time limit: " + commands.hScriptInterp.timeLimit + "s");
	}

	function commandCopy(args:Array<String>) {
		var mode = args.length > 0 ? args[0].toLowerCase() : "log";
		var text = mode == "result" ? commands.describe(commands.lastResult) : exportLog(true);
		#if lime
		lime.system.Clipboard.text = text;
		logConfirmation("copied " + text.length + " characters");
		#else
		logWarning("clipboard is not available");
		#end
	}

	#if sys
	function commandSave(args:Array<String>) {
		if (args.length == 0) {
			logWarning("usage: save path");
			return;
		}
		var path = args.join(" ");
		sys.io.File.saveContent(path, exportLog());
		logConfirmation("saved log to " + path);
	}
	#end

	function saveHistory() {
		if (historyKey == null) {
			return;
		}
		#if openfl
		try {
			var save = openfl.net.SharedObject.getLocal(historyKey);
			save.data.history = _historyArray.slice(0, maxHistory);
			save.flush();
		} catch (e:Dynamic) {}
		#end
	}


	public function showConsole() {
		visible = true;
		if (!enabled) {
			return;
		}
		interfc.showConsole();
		if (onShow != null) onShow();
	}

	public function hideConsole() {
		var wasVisible = visible;
		visible = false;
		if (!enabled) {
			return;
		}
		interfc.hideConsole();
		if (wasVisible && onHide != null) onHide();
	}


	public function enable() {
		enabled = true;
		if (visible) {
			interfc.showConsole();
		}
		if (monitor.visible) {
			interfc.showMonitor();
		}
		if (profiler.visible) {
			interfc.showProfiler();
		}
		input.enable();
	}


	public function disable() {
		enabled = false;
		interfc.hideConsole();
		interfc.hideMonitor();
		interfc.hideProfiler();
		input.disable();
	}

	public function setConsoleKey(keyCode:Int, ctrlKey:Bool = false, shiftKey:Bool = false, altKey:Bool = false) {
		consoleKey = makeShorcutKey(keyCode, ctrlKey, shiftKey, altKey);
	}

	public function setMonitorKey(keyCode:Int, ctrlKey:Bool = false, shiftKey:Bool = false, altKey:Bool = false) {
		monitorKey = makeShorcutKey(keyCode, ctrlKey, shiftKey, altKey);
	}

	public function setProfilerKey(keyCode:Int, ctrlKey:Bool = false, shiftKey:Bool = false, altKey:Bool = false) {
		profilerKey = makeShorcutKey(keyCode, ctrlKey, shiftKey, altKey);
	}

	function makeShorcutKey(keyCode:Int, ctrlKey:Bool = false, shiftKey:Bool = false, altKey:Bool = false):SCKey {
		return {
			altKey:altKey,
			ctrlKey:ctrlKey,
			shiftKey:shiftKey,
			keycode:keyCode,
		}
	}


	public function log(data:Dynamic, color:Int = -1) {

		if (!Std.isOfType(data, Float) && !Std.isOfType(data, Bool) && data == "") {
			return;
		}

		var entry:LogEntry = {
			text: Std.string(data),
			color: color,
			level: levelOf(color),
			time: haxe.Timer.stamp(),
		};
		if (captures.length > 0) {
			captures[captures.length - 1].push(entry);
			return;
		}
		entries.push(entry);
		if (entries.length > maxEntries) {
			entries.splice(0, entries.length - maxEntries);
		}
		for (listener in logListeners.copy()) {
			try {
				listener(entry);
			} catch (e:Dynamic) {}
		}

		if (!matchesFilter(entry)) {
			return;
		}

		interfc.log(format(entry), color);

		#if js
		// dispatches log inside a js event
		var scolor = StringTools.hex(color, 6);
		var s = Std.string(data);

		// js Lib.eval does not support \n in strings, so split the string and log each line.
		s = StringTools.replace(s, "\n", "\\n");
		Lib.eval (
				'var event = new CustomEvent("console_log", { detail: { data:"' + s + '", color:"' + scolor + '" }}); ' +
				'document.dispatchEvent(event);'
			);
		#end
	}

	/**
	 * Collects everything logged until `endCapture`, instead of showing it.
	 */
	public function beginCapture() {
		captures.push([]);
	}

	public function endCapture():Array<LogEntry> {
		return captures.length > 0 ? captures.pop() : [];
	}

	public function logConfirmation(data:Dynamic) {
		log(data, DCThemes.current.LOG_CON);
	}

	public function logInfo(data:Dynamic) {
		log(data, DCThemes.current.LOG_INF);
	}

	public function logError(data:Dynamic) {
		log(data, DCThemes.current.LOG_ERR);
	}

	public function logWarning(data:Dynamic) {
		log(data, DCThemes.current.LOG_WAR);
	}

	/**
	 * Clears input text;
	 */
	public function clearConsole(args:Array<String> = null) {
		entries = [];
		interfc.clearConsole();
	}

	public function clearHistory() {
		_historyArray = new Array<String>();
		_historyIndex = -1;
	}


	public function monitorField(object:Dynamic, fieldName:String, alias:String) {

		if (fieldName == null || fieldName == "") {
			logError("invalid fieldName");
			return;
		}

		if (alias == null || alias == "") {
			logError("invalid alias");
			return;
		}

		if (object == null || !Reflect.isObject(object)) {
			logError("invalid object.");
			return;
		}

		try {
			Reflect.getProperty(object, fieldName);
		} catch (e:Dynamic) {
			logError("could not find field: " + fieldName);
			return;
		}

		monitor.addField(object, fieldName, alias);
	}


	public function toggleMonitor(args:Array<String> = null) {
		if (monitor.visible) {
			hideMonitor();
		} else {
			showMonitor();
		}
	}

	public function showMonitor() {
		hideProfiler();
		monitor.show();
		interfc.showMonitor();
	}

	public function hideMonitor() {
		monitor.hide();
		interfc.hideMonitor();
	}


	public function toggleProfiler(args:Array<String> = null) {
		if (profiler.visible) {
			hideProfiler();
		} else {
			showProfiler();
		}
	}

	public function showProfiler() {
		hideMonitor();
		profiler.show();
		interfc.showProfiler();
	}

	public function hideProfiler() {
		profiler.hide();
		interfc.hideProfiler();
	}

	public function prevHistory() {
		_historyIndex--;

		if (_historyIndex < 0) {
			_historyIndex = 0;
		}

		if (_historyIndex > _historyArray.length - 1) {
			return;
		}

		interfc.setInputTxt(_historyArray[_historyIndex]);
		interfc.moveCarretToEnd();
	}

	public function nextHistory() {

		if (_historyIndex + 1 > _historyArray.length - 1) {
			return;
		}

		_historyIndex++;

		interfc.setInputTxt(_historyArray[_historyIndex]);
		interfc.moveCarretToEnd();
	}


	public function processInputLine() {

		var currText = interfc.getInputTxt();
		// no input to process
		if (currText == '' || currText == null) {
			return;
		}

		// HISTORY
		if (_historyArray.length == 0 || _historyArray[0] != currText) {
			_historyArray.insert(0, currText);
		}
		if (_historyArray.length > maxHistory) {
			_historyArray.splice(maxHistory, _historyArray.length - maxHistory);
		}
		saveHistory();
		resetHistoryIndex();
		lastCompletion = [];

		// LOG AND CLEAN PROMPT
		log("> " + currText);
		interfc.clearInput();

		commands.evaluate(currText);
	}

	// returns history index to beggining.
	public function resetHistoryIndex() {
		_historyIndex = -1;
	}

	public function scrollDown() {
		interfc.scrollConsoleDown();
	}

	public function scrollUp() {
		interfc.scrollConsoleUp();
	}

}
