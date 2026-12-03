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

let sys = PythonKit.Python.import("sys")

sys.argv = PythonObject(CommandLine.arguments)
sys.path = PythonObject([UsdPython.path, PySide.path]) + sys.path + PythonObject(plugins)

// prints what went wrong and exits with the code python asks for
let script = String(decoding: PackageResources.main_py, as: UTF8.self)
let failed = PyRun_SimpleStringFlags(script, nil) != 0

// qt and hydra have to go before the process does
Py_FinalizeEx()
exit(failed ? 1 : 0)
