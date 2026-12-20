import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

// On-watch settings: mirrors resources/settings/settings.xml.
function settingsOptions() as Dictionary<String, Array<Array>> {
    var metrics = [[0, 1, 2, 3, 4, 5, 6, 7, 8, 9],
                   [Rez.Strings.MetricSteps, Rez.Strings.MetricCalories, Rez.Strings.MetricVO2Max,
                    Rez.Strings.MetricFloors, Rez.Strings.MetricDistance, Rez.Strings.MetricActiveMinutes,
                    Rez.Strings.MetricStress, Rez.Strings.MetricRecovery, Rez.Strings.MetricBattery,
                    Rez.Strings.MetricBodyBattery]];
    return {
        "AccentColor" => [[0xB6D4C3, 0xD7C3B0, 0xE2A199, 0xDBE3EE],
                          [Rez.Strings.ColorSage, Rez.Strings.ColorSand, Rez.Strings.ColorCoral, Rez.Strings.ColorWhite]],
        "ChartHours" => [[4, 12], [Rez.Strings.FourHours, Rez.Strings.TwelveHours]],
        "Metric1" => metrics,
        "Metric2" => metrics,
        "Metric3" => metrics
    };
}

function settingsChoice(key as String) as Number {
    var index = (settingsOptions()[key] as Array<Array>)[0].indexOf(Application.Properties.getValue(key));
    return index < 0 ? 0 : index;
}

function settingsLabel(key as String, index as Number) as String {
    return WatchUi.loadResource((settingsOptions()[key] as Array<Array>)[1][index] as ResourceId) as String;
}

class fuseSettingsMenu extends WatchUi.Menu2 {
    function initialize() {
        Menu2.initialize({:title => Rez.Strings.AppName});
        var lists = [["AccentColor", Rez.Strings.AccentColorTitle], ["ChartHours", Rez.Strings.ChartHoursTitle],
                     ["Metric1", Rez.Strings.Metric1Title], ["Metric2", Rez.Strings.Metric2Title],
                     ["Metric3", Rez.Strings.Metric3Title]];
        for (var i = 0; i < lists.size(); i += 1) {
            var key = lists[i][0] as String;
            addItem(new WatchUi.MenuItem(lists[i][1] as ResourceId, settingsLabel(key, settingsChoice(key)), key, null));
        }
        addItem(new WatchUi.ToggleMenuItem(Rez.Strings.ShowSecondsTitle, null, "ShowSeconds",
                                           Application.Properties.getValue("ShowSeconds") as Boolean, null));
    }
}

class fuseSettingsDelegate extends WatchUi.Menu2InputDelegate {
    function initialize() {
        Menu2InputDelegate.initialize();
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var key = item.getId() as String;
        if (item instanceof WatchUi.ToggleMenuItem) {
            Application.Properties.setValue(key, item.isEnabled());
            getApp().onSettingsChanged();
            return;
        }
        var labels = (settingsOptions()[key] as Array<Array>)[1];
        var picker = new WatchUi.Menu2({:title => item.getLabel(), :focus => settingsChoice(key)});
        for (var i = 0; i < labels.size(); i += 1) {
            picker.addItem(new WatchUi.MenuItem(labels[i] as ResourceId, null, i, null));
        }
        WatchUi.pushView(picker, new fuseChoiceDelegate(key, item), WatchUi.SLIDE_LEFT);
    }
}

class fuseChoiceDelegate extends WatchUi.Menu2InputDelegate {
    private var _key as String;
    private var _parent as WatchUi.MenuItem;

    function initialize(key as String, parent as WatchUi.MenuItem) {
        Menu2InputDelegate.initialize();
        _key = key;
        _parent = parent;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var index = item.getId() as Number;
        Application.Properties.setValue(_key, (settingsOptions()[_key] as Array<Array>)[0][index] as Number);
        _parent.setSubLabel(settingsLabel(_key, index));
        getApp().onSettingsChanged();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }
}
