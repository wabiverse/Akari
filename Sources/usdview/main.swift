/* -----------------------------------------------------------------
 * :: :  A  K  A  R  I  :                                         ::
 * -----------------------------------------------------------------
 * Redistribution  and  use  in  source  and  binary  forms, with or
 * without  modification,  are permitted provided that the following
 * conditions are met:
 *
 * 1. Redistributions of source code must retain the above copyright
 *    notice, this list of conditions and the following disclaimer.
 *
 * 2. Redistributions  in  binary  form  must  reproduce  the  above
 *    copyright  notice,  this  list of conditions and the following
 *    disclaimer   in   the  documentation  and/or  other  materials
 *    provided with the distribution.
 *
 * 3. Neither the name of  the copyright holder nor the names of its
 *    contributors  may  be  used  to  endorse  or  promote products
 *    derived  from  this  software  without  specific prior written
 *    permission.
 *
 * THIS   SOFTWARE   IS   PROVIDED  BY  THE  COPYRIGHT  HOLDERS  AND
 * CONTRIBUTORS  "AS  IS"  AND  ANY  EXPRESS  OR IMPLIED WARRANTIES,
 * INCLUDING,   BUT  NOT  LIMITED  TO,  THE  IMPLIED  WARRANTIES  OF
 * MERCHANTABILITY   AND   FITNESS  FOR  A  PARTICULAR  PURPOSE  ARE
 * DISCLAIMED.   IN   NO   EVENT   SHALL  THE  COPYRIGHT  HOLDER  OR
 * CONTRIBUTORS  BE  LIABLE  FOR  ANY  DIRECT, INDIRECT, INCIDENTAL,
 * SPECIAL,  EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
 * LIMITED  TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF
 * USE,  DATA,  OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED
 * AND  ON  ANY  THEORY  OF  LIABILITY,  WHETHER IN CONTRACT, STRICT
 * LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN
 * ANY  WAY  OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
 * POSSIBILITY OF SUCH DAMAGE.
 *
 *                               Copyright (C) 2026 Wabi Foundation.
 *                                              All rights reserved.
 * -----------------------------------------------------------------
 *  . x x x . o o o . x x x . : : : .    o  x  o    . : : : .
 * ----------------------------------------------------------------- */

import Foundation
@preconcurrency import PyBundle
import PySide
import Python
import PythonKit
import UsdPython

// usdview as openusd ships it, run by the python inside the app

// apps opened from finder start in the root folder, where usdview can not save anything
if FileManager.default.currentDirectoryPath == "/"
{
  FileManager.default.changeCurrentDirectoryPath(NSHomeDirectory())
}

/// usdview plugins are found through PYTHONPATH, after everything the app brings
let plugins = (ProcessInfo.processInfo.environment["PYTHONPATH"] ?? "").split(separator: ":").map(String.init)

// writing compiled python into the app would break its signature
setenv("PYTHONDONTWRITEBYTECODE", "1", 1)

// modules installed for another python would shadow the ones in the app
setenv("PYTHONNOUSERSITE", "1", 1)

// python only takes in modules before it starts
UsdPython.addModules()
_ = PyBundler.shared

// `usdview --python script.py arguments` runs a script with the python and openusd inside the app
let arguments = CommandLine.arguments
let runsScript = arguments.count > 2 && arguments[1] == "--python"

let sys = PythonKit.Python.import("sys")

sys.argv = PythonObject(runsScript ? Array(arguments.dropFirst(2)) : arguments)
sys.path = PythonObject([UsdPython.path, PySide.path]) + sys.path + PythonObject(plugins)

/// a script finds the modules next to it, the way python itself runs one
let scriptRunner = """
  import os, runpy, sys
  sys.path.insert(0, os.path.dirname(os.path.abspath(sys.argv[0])))
  runpy.run_path(sys.argv[0], run_name="__main__")
  """

// prints what went wrong and exits with the code python asks for
let script = runsScript ? scriptRunner : String(decoding: PackageResources.main_py, as: UTF8.self)
let failed = PyRun_SimpleStringFlags(script, nil) != 0

// qt and hydra have to go before the process does
Py_FinalizeEx()
exit(failed ? 1 : 0)
