//
// main.swift
//
// usdview as openusd ships it, run by the python inside the app
//

import Foundation
@preconcurrency import PyBundle
import PySide
import Python
import PythonKit
import UsdPython

// apps opened from finder start in the root folder, where usdview can not save anything
if FileManager.default.currentDirectoryPath == "/"
{
  FileManager.default.changeCurrentDirectoryPath(NSHomeDirectory())
}

// usdview plugins are found through PYTHONPATH, after everything the app brings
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

// a script finds the modules next to it, the way python itself runs one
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
