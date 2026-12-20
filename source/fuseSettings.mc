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
    var zones = [[0, 1], [Rez.Strings.ZoneMetrics, Rez.Strings.ZoneChart]];
    var charts = [[0, 1, 2, 3, 4, 5, 6, 7],
                  [Rez.Strings.ChartHeartRate, Rez.Strings.MetricBodyBattery, Rez.Strings.MetricStress,
                   Rez.Strings.ChartPulseOx, Rez.Strings.ChartElevation, Rez.Strings.ChartLoad,
                   Rez.Strings.ChartTemperature, Rez.Strings.ChartSteps]];
    return {
        "AccentColor" => [[0xB6D4C3, 0xD7C3B0, 0xE2A199, 0xDBE3EE, 0xA9C8E8, 0xE9C46A],
                          [Rez.Strings.ColorSage, Rez.Strings.ColorSand, Rez.Strings.ColorCoral, Rez.Strings.ColorWhite,
                           Rez.Strings.ColorSky, Rez.Strings.ColorAmber]],
        "ChartColor" => [[0xFFBCB4, 0xB6D4C3, 0xD7C3B0, 0xDBE3EE, 0xA9C8E8, 0xE9C46A],
                         [Rez.Strings.ColorCoral, Rez.Strings.ColorSage, Rez.Strings.ColorSand, Rez.Strings.ColorWhite,
                          Rez.Strings.ColorSky, Rez.Strings.ColorAmber]],
        "ChartHours" => [[4, 12], [Rez.Strings.FourHours, Rez.Strings.TwelveHours]],
        "Ring" => [[0, 1, 2, 3, 4, 5],
                   [Rez.Strings.RingOff, Rez.Strings.MetricSteps, Rez.Strings.MetricFloors, Rez.Strings.RingIntensity,
                    Rez.Strings.MetricBodyBattery, Rez.Strings.MetricBattery]],
        "TopZone" => zones,
        "TopChart" => charts,
        "Top1" => metrics,
        "Top2" => metrics,
        "Top3" => metrics,
        "BottomZone" => zones,
        "BottomChart" => charts,
        "Bottom1" => metrics,
        "Bottom2" => metrics,
        "Bottom3" => metrics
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
        var lists = [["AccentColor", Rez.Strings.AccentColorTitle],
                     ["ChartColor", Rez.Strings.ChartColorTitle], ["ChartHours", Rez.Strings.ChartHoursTitle],
                     ["Ring", Rez.Strings.RingTitle],
                     ["TopZone", Rez.Strings.TopZoneTitle], ["TopChart", Rez.Strings.TopChartTitle],
                     ["Top1", Rez.Strings.Top1Title], ["Top2", Rez.Strings.Top2Title], ["Top3", Rez.Strings.Top3Title],
                     ["BottomZone", Rez.Strings.BottomZoneTitle], ["BottomChart", Rez.Strings.BottomChartTitle],
                     ["Bottom1", Rez.Strings.Bottom1Title], ["Bottom2", Rez.Strings.Bottom2Title],
                     ["Bottom3", Rez.Strings.Bottom3Title]];
        for (var i = 0; i < lists.size(); i += 1) {
            var key = lists[i][0] as String;
            addItem(new WatchUi.MenuItem(lists[i][1] as ResourceId, settingsLabel(key, settingsChoice(key)), key, null));
        }
        addItem(new WatchUi.ToggleMenuItem(Rez.Strings.ShowSecondsTitle, null, "ShowSeconds",
                                           Application.Properties.getValue("ShowSeconds") as Boolean, null));
        addItem(new WatchUi.ToggleMenuItem(Rez.Strings.DateAboveTitle, null, "DateAbove",
                                           Application.Properties.getValue("DateAbove") as Boolean, null));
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
