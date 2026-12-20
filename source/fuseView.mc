import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.SensorHistory;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.UserProfile;
import Toybox.WatchUi;

// Layout coordinates are FR970 pixels. Structure follows the Stitch design, enlarged for the
// 326 ppi watch so all content stays inside r 205 (the ring ticks start at r 213).
// Text y values are baselines.
class fuseView extends WatchUi.WatchFace {
    private const ON_SURFACE = 0xDBE3EE;
    private const ON_SURFACE_VARIANT = 0xC2C8C2;
    private const SECONDARY = 0xD7C3B0;
    private const TERTIARY = 0xFFBCB4;
    private const TRACK = 0x1B222A;
    private const GRID = 0x171917;
    private const TICK = 0x1E201E;
    private const CHART_FILL = 0x2A2221;
    private const RESTING = 0xB3847E;
    private const OUTLINE = 0x8C928D;
    private const AOD = 0x777777;
    private const RING_START = 240.97;
    private const RING_SWEEP = 302.2;
    // Stitch chart 260x48 viewBox stretched to 300x42 px.
    private const CHART_X = 77;
    private const CHART_Y = 104;
    private const CHART_UNIT_X = 1.1538;
    private const CHART_UNIT_Y = 0.875;

    private var _sleeping as Boolean = false;
    private var _lastHistoryUpdate as Number = 0;
    private var _lastHeartRateTime as Number = 0;
    private var _history as Array<Number> = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
    private var _heartRate as Number? = null;
    private var _scan as ActivityMonitor.HeartRateIterator? = null;
    private var _scanHours as Number = 4;
    private var _scanStart as Number = 0;
    private var _scanSums as Array<Number> = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
    private var _scanCounts as Array<Number> = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
    private var _scanLatest as Number? = null;
    private var _scanLatestTime as Number = 0;
    private var _scale as Float = 1.0;
    private var _xOffset as Number = 0;
    private var _yOffset as Number = 0;
    private var _timeFont as Graphics.FontType = Graphics.FONT_NUMBER_HOT;
    private var _metricFont as Graphics.FontType = Graphics.FONT_SMALL;
    private var _bodyFont as Graphics.FontType = Graphics.FONT_TINY;
    private var _labelFont as Graphics.FontType = Graphics.FONT_XTINY;
    private var _widgetValueFont as Graphics.FontType = Graphics.FONT_SMALL;
    private var _widgetLabelFont as Graphics.FontType = Graphics.FONT_XTINY;
    private var _iconFont as Graphics.FontType = Graphics.FONT_XTINY;
    private var _smallIconFont as Graphics.FontType = Graphics.FONT_XTINY;

    function initialize() {
        WatchFace.initialize();
    }

    function onLayout(dc as Dc) as Void {
        var size = dc.getWidth() < dc.getHeight() ? dc.getWidth() : dc.getHeight();
        _scale = size / 454.0;
        _xOffset = (dc.getWidth() - size) / 2;
        _yOffset = (dc.getHeight() - size) / 2;
        _timeFont = Application.loadResource(Rez.Fonts.Time) as Graphics.FontType;
        _metricFont = Application.loadResource(Rez.Fonts.Metric) as Graphics.FontType;
        _bodyFont = Application.loadResource(Rez.Fonts.Body) as Graphics.FontType;
        _labelFont = Application.loadResource(Rez.Fonts.Label) as Graphics.FontType;
        _widgetValueFont = Application.loadResource(Rez.Fonts.WidgetValue) as Graphics.FontType;
        _widgetLabelFont = Application.loadResource(Rez.Fonts.WidgetLabel) as Graphics.FontType;
        _iconFont = Application.loadResource(Rez.Fonts.Icons) as Graphics.FontType;
        _smallIconFont = Application.loadResource(Rez.Fonts.IconsSmall) as Graphics.FontType;
    }

    private function x(value as Numeric) as Float {
        return (_xOffset + value * _scale).toFloat();
    }

    private function y(value as Numeric) as Float {
        return (_yOffset + value * _scale).toFloat();
    }

    private function round(value as Float) as Number {
        return Math.floor(value + 0.5).toNumber();
    }

    private function width(dc as Dc, value as String, font as Graphics.FontType) as Number {
        return dc.getTextWidthInPixels(value, font);
    }

    // Bitmap glyphs are drawn 1:1, so positions are rounded to whole pixels.
    private function text(dc as Dc, left as Numeric, baseline as Numeric, font as Graphics.FontType,
                          value as String, color as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(round(x(left)), round(y(baseline)) - Graphics.getFontAscent(font), font, value,
                    Graphics.TEXT_JUSTIFY_LEFT);
    }

    private function centered(dc as Dc, center as Numeric, baseline as Numeric, font as Graphics.FontType,
                              value as String, color as Number) as Void {
        text(dc, center - width(dc, value, font) / 2.0, baseline, font, value, color);
    }

    // History can hold thousands of samples (dense during activities), so one scan is spread over
    // several updates, at most 1000 samples each, to stay under the watchdog limit.
    private function refreshHistory(now as Number) as Void {
        if (_scan == null) {
            _scanHours = Application.Properties.getValue("ChartHours") as Number;
            _scan = ActivityMonitor.getHeartRateHistory(new Time.Duration(_scanHours * 3600), true);
            _scanStart = now;
            _scanSums = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
            _scanCounts = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
            _scanLatest = null;
            _scanLatestTime = 0;
            _lastHistoryUpdate = now;
        }
        var window = _scanHours * 3600;
        var sample = (_scan as ActivityMonitor.HeartRateIterator).next();
        var count = 0;
        while (sample != null) {
            var rate = sample.heartRate;
            var when = sample.when;
            if (rate != null && when != null && rate != ActivityMonitor.INVALID_HR_SAMPLE && rate > 0) {
                var age = _scanStart - when.value();
                if (age >= window) { break; }
                if (age >= 0) {
                    if (_scanLatest == null && age <= 600) {
                        _scanLatest = rate;
                        _scanLatestTime = when.value();
                    }
                    var bucket = 11 - (age * 12 / window);
                    _scanSums[bucket] += rate;
                    _scanCounts[bucket] += 1;
                }
            }
            count += 1;
            if (count >= 1000) { return; }
            sample = (_scan as ActivityMonitor.HeartRateIterator).next();
        }

        for (var i = 0; i < 12; i += 1) {
            if (_scanCounts[i] > 0) {
                _scanSums[i] = _scanSums[i] / _scanCounts[i];
            }
        }
        _history = _scanSums;
        _heartRate = _scanLatest;
        _lastHeartRateTime = _scanLatestTime;
        _scan = null;
    }

    private function chartX(value as Numeric) as Float {
        return x(CHART_X + value * CHART_UNIT_X);
    }

    private function chartY(value as Numeric) as Float {
        return y(CHART_Y + value * CHART_UNIT_Y);
    }

    private function drawChart(dc as Dc, resting as Number?) as Void {
        dc.setPenWidth(1);
        dc.setColor(GRID, Graphics.COLOR_TRANSPARENT);
        for (var line = 0; line < 4; line += 1) {
            dc.drawLine(chartX(0), chartY(10 + line * 12), chartX(260), chartY(10 + line * 12));
        }

        var min = 250;
        var max = 0;
        for (var i = 0; i < 12; i += 1) {
            if (_history[i] > 0) {
                if (_history[i] < min) { min = _history[i]; }
                if (_history[i] > max) { max = _history[i]; }
            }
        }
        if (resting != null && max > 0) {
            if (resting < min) { min = resting; }
            if (resting > max) { max = resting; }
        }
        if (max == 0) {
            centered(dc, 227, 132, _labelFont, "--", ON_SURFACE_VARIANT);
            return;
        }
        if (max - min < 20) {
            var middle = (max + min) / 2;
            min = middle - 10;
            max = middle + 10;
        }

        var points = new [12];
        for (var j = 0; j < 12; j += 1) {
            if (_history[j] > 0) {
                points[j] = [chartX(10 + j * 240.0 / 11), chartY(32 - (_history[j] - min) * 22.0 / (max - min))];
            }
        }

        dc.setColor(CHART_FILL, Graphics.COLOR_TRANSPARENT);
        var start = -1;
        for (var k = 0; k <= 12; k += 1) {
            if (k < 12 && points[k] != null) {
                if (start < 0) { start = k; }
            } else if (start >= 0) {
                if (k - start > 1) {
                    var area = [] as Array<[Numeric, Numeric]>;
                    for (var p = start; p < k; p += 1) {
                        area.add(points[p] as [Numeric, Numeric]);
                    }
                    area.add([(points[k - 1] as Array<Float>)[0], chartY(46)]);
                    area.add([(points[start] as Array<Float>)[0], chartY(46)]);
                    dc.fillPolygon(area);
                }
                start = -1;
            }
        }

        // Stitch resting-HR baseline: 1.5 wide, 3 on / 4 off, tertiary at 70% opacity.
        if (resting != null) {
            var restY = chartY(32 - (resting - min) * 22.0 / (max - min));
            dc.setPenWidth(1);
            dc.setColor(RESTING, Graphics.COLOR_TRANSPARENT);
            for (var d = 10; d < 250; d += 7) {
                dc.drawLine(chartX(d), restY, chartX(d + 3 < 250 ? d + 3 : 250), restY);
            }
        }

        dc.setPenWidth(3);
        dc.setColor(TERTIARY, Graphics.COLOR_TRANSPARENT);
        for (var m = 1; m < 12; m += 1) {
            if (points[m] != null && points[m - 1] != null) {
                var a = points[m - 1] as Array<Float>;
                var b = points[m] as Array<Float>;
                dc.drawLine(a[0], a[1], b[0], b[1]);
            }
        }
        for (var n = 0; n < 12; n += 1) {
            if (points[n] != null) {
                var point = points[n] as Array<Float>;
                dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
                dc.fillCircle(point[0], point[1], 4.5 * _scale);
                dc.setColor(TERTIARY, Graphics.COLOR_TRANSPARENT);
                dc.drawCircle(point[0], point[1], 4.5 * _scale);
            }
        }
    }

    private function number(value as Number?) as String {
        if (value == null) { return "--"; }
        if (value >= 1000000) { return (value / 1000000).format("%d") + "M"; }
        if (value >= 100000) { return (value / 1000).format("%d") + "K"; }
        if (value < 1000) { return value.format("%d"); }
        return (value / 1000).format("%d") + "," + (value % 1000).format("%03d");
    }

    private function drawRing(dc as Dc, accent as Number, steps as Number?, stepGoal as Number?) as Void {
        dc.setPenWidth(1);
        dc.setColor(TICK, Graphics.COLOR_TRANSPARENT);
        for (var hour = 0; hour < 12; hour += 1) {
            var angle = Math.PI * hour / 6;
            var sin = Math.sin(angle);
            var cos = Math.cos(angle);
            dc.drawLine(x(227 + 213 * sin), y(227 - 213 * cos), x(227 + 221 * sin), y(227 - 221 * cos));
        }

        dc.setPenWidth(round(3 * _scale));
        dc.setColor(TRACK, Graphics.COLOR_TRANSPARENT);
        dc.drawArc(x(227), y(227), 221 * _scale, Graphics.ARC_CLOCKWISE, RING_START, RING_START - RING_SWEEP);
        if (stepGoal != null && stepGoal > 0 && steps != null && steps > 0) {
            var progress = steps > stepGoal ? 1.0 : steps.toFloat() / stepGoal;
            dc.setColor(accent, Graphics.COLOR_TRANSPARENT);
            dc.drawArc(x(227), y(227), 221 * _scale, Graphics.ARC_CLOCKWISE, RING_START,
                       RING_START - RING_SWEEP * progress);
        }
    }

    // Icon glyphs fill a size x size box whose top-left is (left, top).
    private function icon(dc as Dc, left as Numeric, top as Numeric, font as Graphics.FontType, size as Number,
                          glyph as String, color as Number) as Void {
        text(dc, left, top + size, font, glyph, color);
    }

    // Metric slot setting values: 0 steps, 1 kcal, 2 VO2, 3 floors, 4 distance, 5 active minutes,
    // 6 stress, 7 recovery hours, 8 watch battery, 9 body battery. Returns [label, value, icon].
    private function metric(id as Number, info as ActivityMonitor.Info, profile as UserProfile.Profile) as Array<String> {
        if (id == 1) { return ["KCAL", number(info.calories), Icons.CALORIES]; }
        if (id == 2) { return ["VO2", number(profile.vo2maxRunning), Icons.VO2]; }
        if (id == 3) { return ["FLOORS", number(info.floorsClimbed), Icons.FLOORS]; }
        if (id == 4) {
            var statute = System.getDeviceSettings().distanceUnits == System.UNIT_STATUTE;
            var value = "--";
            if (info.distance != null) {
                var distance = (info.distance as Number) / (statute ? 160934.4 : 100000.0);
                value = distance.format(distance < 100 ? "%.1f" : "%d");
            }
            return [statute ? "MI" : "KM", value, Icons.DISTANCE];
        }
        if (id == 5) {
            var active = info.activeMinutesDay;
            return ["ACTIVE", number(active != null ? active.total : null), Icons.ACTIVE_MINUTES];
        }
        if (id == 6) { return ["STRESS", number(info.stressScore), Icons.STRESS]; }
        if (id == 7) { return ["RECOVERY", number(info.timeToRecovery), Icons.RECOVERY]; }
        if (id == 9) {
            var level = null;
            if (SensorHistory has :getBodyBatteryHistory) {
                var sample = SensorHistory.getBodyBatteryHistory({:period => 1}).next();
                if (sample != null && sample.data != null) { level = (sample.data as Numeric).toNumber(); }
            }
            return ["BODY BATT", number(level), Icons.BODY_BATTERY];
        }
        if (id == 8) { return ["BATTERY", System.getSystemStats().battery.format("%d") + "%", Icons.BATTERY_FULL]; }
        return ["STEPS", number(info.steps), Icons.STEPS];
    }

    // Label row: 20 px icon, 5 px gap, label, centred on the column; value 32 px below.
    private function drawMetric(dc as Dc, center as Numeric, baseline as Numeric, label as String, color as Number,
                                value as String, glyph as String) as Void {
        var left = center - (20 + 5 + width(dc, label, _widgetLabelFont)) / 2.0;
        icon(dc, left, baseline - 16, _smallIconFont, 20, glyph, color);
        text(dc, left + 25, baseline, _widgetLabelFont, label, color);
        centered(dc, center, baseline + 32, _widgetValueFont, value, ON_SURFACE);
    }

    function onUpdate(dc as Dc) as Void {
        var now = Time.now().value();
        var clock = System.getClockTime();
        var date = Gregorian.info(Time.now(), Time.FORMAT_MEDIUM);
        var hour = clock.hour;
        if (!System.getDeviceSettings().is24Hour) {
            hour = hour % 12;
            if (hour == 0) { hour = 12; }
        }
        var time = hour.format("%02d") + ":" + clock.min.format("%02d");
        var dateText = date.day_of_week.toString().toUpper() + " " + date.day.format("%d") + " " + date.month.toString().toUpper();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }

        if (_sleeping) {
            // AMOLED burn-in: Garmin recommends moving static content up to 4 px each minute.
            var dx = (clock.min % 3 - 1) * 4;
            var dy = (clock.min / 3 % 3 - 1) * 4;
            centered(dc, 227 + dx, 258 + dy, _timeFont, time, AOD);
            centered(dc, 227 + dx, 296 + dy, _bodyFont, dateText, AOD);
            return;
        }

        if (_scan != null || _lastHistoryUpdate == 0 || now - _lastHistoryUpdate >= 300 || now < _lastHistoryUpdate) {
            refreshHistory(now);
        }
        var info = ActivityMonitor.getInfo();
        var profile = UserProfile.getProfile();
        var accent = Application.Properties.getValue("AccentColor") as Number;

        drawRing(dc, accent, info.steps, info.stepGoal);

        // Heart-rate header: 28 px icon, 6 px gap, value, 6 px gap, BPM on one baseline.
        var currentHeartRate = now - _lastHeartRateTime <= 600 ? _heartRate : null;
        var heartText = number(currentHeartRate);
        var heartWidth = width(dc, heartText, _metricFont);
        var heartLeft = 227 - (28 + 6 + heartWidth + 6 + width(dc, "BPM", _labelFont)) / 2.0;
        icon(dc, heartLeft, 64, _iconFont, 28, Icons.HEART, TERTIARY);
        text(dc, heartLeft + 34, 92, _metricFont, heartText, ON_SURFACE);
        text(dc, heartLeft + 40 + heartWidth, 92, _labelFont, "BPM", TERTIARY);
        drawChart(dc, profile.restingHeartRate);

        // Time row: digits are centred; seconds hang off the right, top-aligned with a 6 px gap.
        centered(dc, 227, 258, _timeFont, time, ON_SURFACE);
        if (Application.Properties.getValue("ShowSeconds") as Boolean) {
            text(dc, 227 + width(dc, time, _timeFont) / 2.0 + 6, 192, _metricFont, clock.sec.format("%02d"), accent);
        }
        // Date row: date centred under the time digits; dot and 28 px alarm icon hang off the right
        // with 12 px gaps. Next-alarm time has no Connect IQ API.
        centered(dc, 227, 296, _bodyFont, dateText, ON_SURFACE_VARIANT);
        if (System.getDeviceSettings().alarmCount > 0) {
            var dotLeft = 227 + width(dc, dateText, _bodyFont) / 2.0 + 12;
            text(dc, dotLeft, 296, _bodyFont, "\u00b7", OUTLINE);
            icon(dc, dotLeft + width(dc, "\u00b7", _bodyFont) + 12, 272, _iconFont, 28, Icons.ALARM, SECONDARY);
        }

        // Outer columns sit 32 px higher so the row follows the ring.
        var columns = [119, 227, 335];
        var baselines = [324, 356, 324];
        var colors = [accent, SECONDARY, TERTIARY];
        for (var slot = 0; slot < 3; slot += 1) {
            var shown = metric(Application.Properties.getValue("Metric" + (slot + 1)) as Number, info, profile);
            drawMetric(dc, columns[slot], baselines[slot], shown[0], colors[slot], shown[1], shown[2]);
        }
    }

    function onSettingsChanged() as Void {
        _lastHistoryUpdate = 0;
        _scan = null;
    }

    function onExitSleep() as Void {
        _sleeping = false;
    }

    function onEnterSleep() as Void {
        _sleeping = true;
    }
}
