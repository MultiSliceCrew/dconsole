#if openfl
package pgr.dconsole.input;

import openfl.Lib;
import openfl.events.Event;
import openfl.events.KeyboardEvent;
import openfl.events.TouchEvent;
import openfl.ui.Keyboard;
import pgr.dconsole.DConsole;

class DCOpenflInput implements DCInput {

	public static inline var LISTENER_PRIORITY:Int = 1000;

	public var console:DConsole;

	public var touchFingers(default, null):Int = 0;
	public var touchHoldTime(default, null):Float = 1;
	public var blockGameInput:Bool = true;

	var activeTouches:Map<Int, Bool> = new Map();
	var touchCount:Int = 0;
	var touchStart:Float = -1;
	var touchFired:Bool = false;
	var enabled:Bool = false;

	public function new() {}

	public function init() {
		enable();
	}

	public function enable() {
		disable();
		var stage = Lib.current.stage;
		stage.addEventListener(KeyboardEvent.KEY_UP, onKeyUp, false, LISTENER_PRIORITY);
		stage.addEventListener(KeyboardEvent.KEY_DOWN, onKeyDown, false, LISTENER_PRIORITY);
		enabled = true;
		updateTouchListeners();
	}

	public function disable() {
		var stage = Lib.current.stage;
		stage.removeEventListener(KeyboardEvent.KEY_UP, onKeyUp, false);
		stage.removeEventListener(KeyboardEvent.KEY_DOWN, onKeyDown, false);
		enabled = false;
		updateTouchListeners();
	}

	public function setTouchToggle(fingers:Int, holdTime:Float = 1) {
		touchFingers = fingers < 0 ? 0 : fingers;
		touchHoldTime = holdTime < 0 ? 0 : holdTime;
		updateTouchListeners();
	}

	function updateTouchListeners() {
		var stage = Lib.current.stage;
		stage.removeEventListener(TouchEvent.TOUCH_BEGIN, onTouchBegin);
		stage.removeEventListener(TouchEvent.TOUCH_END, onTouchEnd);
		stage.removeEventListener(Event.ENTER_FRAME, onEnterFrame);
		activeTouches.clear();
		touchCount = 0;
		touchStart = -1;
		touchFired = false;
		if (!enabled || touchFingers <= 0) {
			return;
		}
		stage.addEventListener(TouchEvent.TOUCH_BEGIN, onTouchBegin, false, LISTENER_PRIORITY);
		stage.addEventListener(TouchEvent.TOUCH_END, onTouchEnd, false, LISTENER_PRIORITY);
		stage.addEventListener(Event.ENTER_FRAME, onEnterFrame);
	}

	function onTouchBegin(e:TouchEvent) {
		if (!activeTouches.exists(e.touchPointID)) {
			activeTouches.set(e.touchPointID, true);
			touchCount++;
		}
		if (touchCount >= touchFingers && touchStart < 0) {
			touchStart = haxe.Timer.stamp();
			touchFired = false;
		}
	}

	function onTouchEnd(e:TouchEvent) {
		if (activeTouches.remove(e.touchPointID)) {
			touchCount--;
		}
		if (touchCount < touchFingers) {
			touchStart = -1;
			touchFired = false;
		}
	}

	function onEnterFrame(e:Event) {
		if (touchStart < 0 || touchFired) {
			return;
		}
		if (haxe.Timer.stamp() - touchStart >= touchHoldTime) {
			touchFired = true;
			console.toggleConsole();
		}
	}

	function onKeyDown(e:KeyboardEvent):Void {
		if (!console.enabled) {
			return;
		}
		if (!console.visible) {
			if (console.scripting != null && console.scripting.handleKey(e.keyCode, e.ctrlKey, e.shiftKey, e.altKey) && blockGameInput) {
				e.stopImmediatePropagation();
			}
			return;
		}
		if (matchesKey(console.autocompleteKey, e) && console.interfc.getInputTxt() != "") {
			console.autocomplete();
		} else switch (e.keyCode) {
			case Keyboard.PAGE_DOWN: console.scrollDown();
			case Keyboard.PAGE_UP: console.scrollUp();
			case Keyboard.UP: console.nextHistory();
			case Keyboard.DOWN: console.prevHistory();
			case Keyboard.L if (e.ctrlKey): console.clearConsole();
			default:
		}
		if (blockGameInput) {
			e.stopImmediatePropagation();
		}
	}

	function onKeyUp(e:KeyboardEvent):Void {
		if (matchesKey(console.monitorKey, e)) {
			console.toggleMonitor();
			return;
		}

		if (matchesKey(console.profilerKey, e)) {
			console.toggleProfiler();
			return;
		}

		if (console.visible && matchesKey(console.autocompleteKey, e) && console.interfc.getInputTxt() != "") {
			if (blockGameInput) e.stopImmediatePropagation();
			return;
		}

		if (matchesKey(console.consoleKey, e)) {
			console.toggleConsole();
			if (blockGameInput) e.stopImmediatePropagation();
			return;
		}

		if (!console.visible) {
			return;
		}

		switch (e.keyCode) {
			case Keyboard.ENTER, Keyboard.NUMPAD_ENTER: console.processInputLine();
			case Keyboard.ESCAPE: console.hideConsole();
			case Keyboard.PAGE_DOWN, Keyboard.PAGE_UP, Keyboard.UP, Keyboard.DOWN:
			default: console.resetHistoryIndex();
		}

		if (blockGameInput) {
			e.stopImmediatePropagation();
		}
	}

	function matchesKey(key:SCKey, e:KeyboardEvent) {
		return key != null
			&& key.keycode == cast(e.keyCode, Int)
			&& key.altKey == e.altKey
			&& key.ctrlKey == e.ctrlKey
			&& key.shiftKey == e.shiftKey;
	}
}
#end
