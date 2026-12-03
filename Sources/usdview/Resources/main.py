# usdview as openusd ships it, plus files opened from finder or dropped on the dock icon

import logging
import signal
import sys

from pxr import Usdviewq
from pxr.Usdviewq.qt import QtCore, QtWidgets


class Application(QtWidgets.QApplication):
    """holds on to files macos asks to open until there is a window for them"""

    controller = None
    waiting = None

    def event(self, event):
        if event.type() == QtCore.QEvent.Type.FileOpen and event.file():
            self.waiting = event.file()
            QtCore.QTimer.singleShot(0, self.openWaiting)
            return True

        return super().event(event)

    def openWaiting(self):
        if self.controller is None or self.waiting is None:
            return

        path, self.waiting = self.waiting, None

        self.controller._parserData.usdFile = path
        self.controller._mainWindow.setWindowTitle(path)
        self.controller._reopenStage()


class Launcher(Usdviewq.Launcher):
    def LaunchProcess(self, arguments, app, controller):
        app.controller = controller
        app.openWaiting()

        super().LaunchProcess(arguments, app, controller)


# the launcher makes its application by this name
QtWidgets.QApplication = Application

# pyopengl mentions on every launch that the app has no numpy, which usdview never uses
logging.getLogger("OpenGL.plugins").setLevel(logging.ERROR)

# lets ctrl c in a terminal quit the app
signal.signal(signal.SIGINT, signal.SIG_DFL)

try:
    Launcher().Run()
except Usdviewq.InvalidUsdviewOption as error:
    print("ERROR: " + str(error), file=sys.stderr)
    sys.exit(1)
