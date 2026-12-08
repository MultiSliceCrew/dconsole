package pgr.dconsole;

import haxe.CallStack;
import hscript.Expr.Error;
import hscript.Interp;
import hscript.Parser;
import pgr.dconsole.DCUtil.ALIAS_TYPE;


typedef Command = {
	callback:Array<String>->Void, 	// the command callback receiving the list of arguments as a parameter
	alias:String, 					// the command name (must be unique)
	shortcut:String, 				// (optional) another key input to call this command (must also be unique)
	description:String, 			// short description of what the command does
	help:String, 					// extended description on how to use the command
}

typedef Func = {
	callback:Dynamic,
	description:String,
}

/**
 * DCCommands contains the logic used by GC to execute the commands
 * given by the user.
 *
 * @author TiagoLr ( ~~~ProG4mr~~~ )
 */
@:access(hscript.Interp)
class DCCommands
{
	public var functionsMap:Map<String, Func> = new Map<String, Func>();
	public var objectsMap:Map<String, Dynamic> = new Map<String, Dynamic>();
	public var commandsMap:Map < String, Command > = new Map < String, Command > ();
	public var classMap:Map < String, Class<Dynamic>> = new Map < String, Class<Dynamic>>();
	public var hScriptParser:Parser;
	public var hScriptInterp:DCInterp;
	public var printErrorStack:Bool = false;
	public var maxOutputDepth:Int = 2;
	public var maxOutputItems:Int = 30;
	public var lastResult:Dynamic = null;
	
	private var _console:DConsole;

	public function new(console:DConsole) {
		
		_console = console;
		
		hScriptParser = new Parser();
		hScriptParser.allowTypes = true;
		hScriptParser.allowJSON = true;
		hScriptInterp = new DCInterp();
		hScriptInterp.variables.set("objectsMap", objectsMap);
		registerClass(Math, "Math");
		registerClass(Std, "Std");
		registerClass(StringTools, "StringTools");
		registerClass(Reflect, "Reflect");
		registerClass(Type, "Type");
		registerClass(Lambda, "Lambda");
	}

	public static function splitArgs(input:String):Array<String> {
		var result:Array<String> = [];
		var current = new StringBuf();
		var quote = 0;
		var hasToken = false;
		var i = 0;
		while (i < input.length) {
			var c = input.charCodeAt(i);
			if (quote != 0) {
				if (c == "\\".code && i + 1 < input.length) {
					i++;
					current.addChar(input.charCodeAt(i));
				} else if (c == quote) {
					quote = 0;
				} else {
					current.addChar(c);
				}
			} else if (c == '"'.code || c == "'".code) {
				quote = c;
				hasToken = true;
			} else if (c == " ".code || c == "\t".code) {
				if (hasToken) {
					result.push(current.toString());
					current = new StringBuf();
					hasToken = false;
				}
			} else {
				current.addChar(c);
				hasToken = true;
			}
			i++;
		}
		if (hasToken) {
			result.push(current.toString());
		}
		return result;
	}

	public function run(input:String):Dynamic {
		var code = StringTools.trim(input);
		if (!StringTools.endsWith(code, ";") && !StringTools.endsWith(code, "}")) {
			code += ";";
		}
		var program = hScriptParser.parseString(code, "console");
		hScriptInterp.beginRun();
		var result = hScriptInterp.exprReturn(program);
		lastResult = result;
		hScriptInterp.variables.set("_", result);
		return result;
	}

	public function describe(value:Dynamic):String {
		return hscript.Inspect.valueToString(value, maxOutputDepth, maxOutputItems);
	}

	public function formatError(e:Dynamic):String {
		if (Std.isOfType(e, hscript.Expr.Error)) {
			return hscript.Printer.errorToString(e);
		}
		return Std.string(e);
	}

	public function complete(input:String):Array<String> {
		var r = ~/([A-Za-z_][A-Za-z0-9_\.]*)$/;
		if (!r.match(input)) {
			return [];
		}
		var path = r.matched(1);
		var dot = path.lastIndexOf(".");
		var results:Array<String> = [];
		if (dot < 0) {
			var lower = path.toLowerCase();
			for (name in hScriptInterp.variables.keys()) {
				if (StringTools.startsWith(name.toLowerCase(), lower)) results.push(name);
			}
			for (command in commandsMap) {
				if (StringTools.startsWith(command.alias, lower) && results.indexOf(command.alias) < 0) results.push(command.alias);
			}
			results.sort(function(a, b) return a.toLowerCase() < b.toLowerCase() ? -1 : 1);
			return results;
		}
		var target:Dynamic = null;
		try {
			target = run(path.substr(0, dot));
		} catch (e:Dynamic) {
			return [];
		}
		return hscript.Inspect.complete(target, path.substr(dot + 1));
	}
	
	public function registerClass(cls:Class<Dynamic>, alias:String) {
		if (!hScriptInterp.variables.exists(alias) && cls != null) {
			hScriptInterp.variables.set(alias, cls);
			classMap.set(alias, cls);
		}
	}
	
	/**
	 * Evaluates input: 
	 * If the first word is a registered command,
	 * call that command and send rest of input as arguments (tokens)
	 * Otherwise let the interpreter handle the input.
	 */
	public function evaluate(input:String) {
		if (_console.scripting != null) {
			_console.scripting.evaluate(input);
			return;
		}
		evaluateSingle(input);
	}

	public function evaluateSingle(input:String) {
		
		var args:Array<String> = splitArgs(input);
		if (args.length == 0) {
			return;
		}
		var commandName = args[0].toLowerCase();
		if (commandName != null && commandName != '') {
			for (command in commandsMap.iterator()) {
				if (commandName == command.alias || commandName == command.shortcut) {
					
					// Command found, execute command instead of using hscrit interp
					args.shift();
					try {
						command.callback(args);
					} catch (e:Dynamic) {
						_console.logError(command.alias + ": " + formatError(e));
					}
					return;
				}
			}
		}
		
		// hscript interp handle input
		try {
			var result = run(input);
			if (result != null) {
				_console.logConfirmation(describe(result));
			}
			
		} 
		catch (e:Dynamic) {
			if (printErrorStack) {
				var stack = CallStack.exceptionStack();
				for (entry in stack) {
					_console.log(entry);
				}
			}
			_console.logError(formatError(e));
		} 
		
	}
	
	public function registerCommand(Function:Array<String>->Void,
										   alias:String, 
										   shortcut:String = "",
										   description:String = "",
										   help:String = "") 
	{
		if (!Reflect.isFunction(Function)) {
			_console.logError("Command function " + Std.string(Function) + " is not valid.");
			return;
		}
		
		alias = DCUtil.formatAlias(this, alias, ALIAS_TYPE.COMMAND);
		if (alias == null) {
			_console.log("Failed to register command, make sure alias or shortcut is correct");
			return;
		}
		
		if (shortcut != "") {
			shortcut = DCUtil.formatAlias(this, shortcut, ALIAS_TYPE.COMMAND);
			// failed to validade this
			if (shortcut == null) {
				shortcut = ""; // no shortcut
			}
		}
		
		var command:Command = { 
			callback:Function,
			alias:alias,
			shortcut:shortcut,
			description:description,
			help:help
		}
		
		commandsMap.set(alias, command);
	}
										   									   
	
	public function registerFunction(Function:Dynamic, alias:String, description:String) {
		
		if (!Reflect.isFunction(Function)) {
			_console.logError("Function " + Std.string(Function) + " is not valid.");
			return;
		}
		
		alias = DCUtil.formatAlias(this, alias, ALIAS_TYPE.FUNCTION);
		if (alias == null) {
			_console.logError("Function " + Std.string(Function) + " alias not valid");
			return;
		}
		
		functionsMap.set(alias, { callback:Function, description:description });
		hScriptInterp.variables.set(alias, Function); // registers var in hscript
	}
	
	
	public function registerObject(object:Dynamic, alias:String) {
		
		if (!Reflect.isObject(object)) {
			_console.logError("dynamic passed is not an object.");
			return;
		}
		
		if (alias == "") {
			alias = DCUtil.formatAlias(this, StringTools.replace(Type.getClassName(Type.getClass(object)).toLowerCase(), '.', '_'), ALIAS_TYPE.OBJECT);
		} else {
			alias = DCUtil.formatAlias(this, alias, ALIAS_TYPE.OBJECT);
		}
		
		if (alias == null) {
			_console.logError("failed to register object " + Type.getClassName(Type.getClass(object)) + " make sure object alias is correct");
			return;
		}
		
		objectsMap.set(alias, object);
		hScriptInterp.variables.set(alias, object); // registers var in hscript
		
	}

	
	public function unregisterFunction(alias:String) {
		
		if (functionsMap.exists(alias)) {
			functionsMap.remove(alias);
			hScriptInterp.variables.remove(alias);
			_console.logInfo(alias + " unregistered.");
			return;
		}
		_console.logError(alias + " not found.");
	}
	
	
	public function unregisterObject(alias:String) {
		
		if (objectsMap.exists(alias)) {
			objectsMap.remove(alias);
			hScriptInterp.variables.remove(alias); // registers var in hscript
			_console.logInfo(alias + " unregistered.");
			return;
		}
		_console.logError(alias + " not found.");
	}
	
	
	public function clearRegistry() {
		functionsMap  = new Map<String, Func>();
		objectsMap	= new Map<String, Dynamic>();
	}

	
	//-------------------------------------------------------------------------------
	//  CONSOLE RUNTIME COMMANDS
	//-------------------------------------------------------------------------------
	public function showHelp(args:Array<String>) {
		var output :String = "\n";
		
		if (args.length > 0) {
			
			// print command help
			var commandName = args[0].toLowerCase();
			if (commandName != null && commandName != '') {
				for (command in commandsMap.iterator()) {
					if (commandName == command.alias || commandName == command.shortcut) {	
						output += "command: " + command.alias.toUpperCase() + '\n';
						if (command.shortcut != "") 
							output += "shortcut: " + '' + command.shortcut.toUpperCase() + '\n';
						output += command.description + '\n\n';
						output += command.help		  + '\n';
						_console.logInfo(output);
						return;
					}
				}
			} else {
				_console.logWarning("Command name not found");
				return;
			}
			
		}  else {
			// print normal help
			output += "Type COMMANDS to view available commands\n"; 
			output += "'PAGEUP' or 'PAGEDOWN' keys to scroll text\n";
			output += "'UP' or 'DOWN' keys to navigate history\n";
			_console.logInfo(output);
		}
	}

	
	public function showCommands(args:Array<String>) {
		var output:String = "";
		
		for (command in commandsMap.iterator()) {
			var line:String = command.alias.toUpperCase();
			if (command.shortcut != "") 
				line += ' ' + '(' + command.shortcut.toUpperCase() + ')';
			line = StringTools.rpad(line, ' ', 20);
			line += command.description + '\n';
			output += line;
		}
		
		_console.logInfo(output);
	}
	

	public function listFunctions(args:Array<String>) {
		var list = "";
		for (key in functionsMap.keys()) {
			var line:String = "";
			line += key;
			line = StringTools.rpad(line, ' ', 20);
			line += functionsMap[key].description + '\n';
			list += line;
		}

		if (list.toString() == "") {
			_console.logInfo("no functions registered.");
			return;
		}
		
		_console.logConfirmation(list);
	}

	
	public function listObjects(args:Array<String>) {
		var list = "";
		for (key in objectsMap.keys())  {
			list += key + '\n'; 
		}

		if (list.toString() == '') {
			_console.logInfo("no objects registered.");
			return;
		} 
		
		_console.logConfirmation(list);
	}
	
	
	public function listClasses(args:Array<String>) {
		var list = "";
		for (key in classMap.keys())  {
			list += key + '\n'; 
		}

		if (list.toString() == '') {
			_console.logInfo("no classes registered.");
			return;
		} 
		
		_console.logConfirmation(list);
	}
	
	//---------------------------------------------------------------------------------
	//  AUX
	//---------------------------------------------------------------------------------
	public function getFunction(alias:String):Dynamic {
		if (functionsMap.exists(alias)) {
			return functionsMap[alias].callback;
		}
		return null;
	}

	
	public function getObject(alias:String) {
		return objectsMap[alias];
	}
	
	public function getCommand(alias:String):Command {
		alias = alias.toLowerCase();
		for (command in commandsMap.iterator()) {
			if (command.alias == alias || command.shortcut == alias) {
				return command;
			}
		}
		return null;
	}
	
	public function getClass(alias:String):Class<Dynamic> {
		return classMap[alias];
	}
	
}
