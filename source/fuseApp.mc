import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class fuseApp extends Application.AppBase {
    private var _view as fuseView?;

    function initialize() {
        AppBase.initialize();
    }

    // onStart() is called on application start up
    function onStart(state as Dictionary?) as Void {
    }

    // onStop() is called when your application is exiting
    function onStop(state as Dictionary?) as Void {
    }

    // Return the initial view of your application here
    function getInitialView() as [Views] or [Views, InputDelegates] {
        _view = new fuseView();
        return [ _view as fuseView ];
    }

    function getSettingsView() as [Views] or [Views, InputDelegates] or Null {
        return [new fuseSettingsMenu(), new fuseSettingsDelegate()];
    }

    // New app settings have been received so trigger a UI update
    function onSettingsChanged() as Void {
        if (_view != null) {
            (_view as fuseView).onSettingsChanged();
        }
        WatchUi.requestUpdate();
    }

}

function getApp() as fuseApp {
    return Application.getApp() as fuseApp;
}