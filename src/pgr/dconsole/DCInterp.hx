package pgr.dconsole;

import hscript.Interp;

class DCInterp extends Interp {

	public function new () {
		super();
		declared = new Array();
		depth = 0;
	}
}
