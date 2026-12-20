import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.UserProfile;
import Toybox.WatchUi;

// Layout coordinates are FR970 pixels measured from the Stitch design
// (392 CSS px display scaled to 454 px and re-centred on the round screen).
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
    private const AOD = 0x777777;
    private const RING_START = 240.97;
    private const RING_SWEEP = 302.2;
    private const CHART_X = 113.03;
    private const CHART_Y = 92.45;
    private const CHART_UNIT = 0.8766;

    private var _sleeping as Boolean = false;
    private var _lastHistoryUpdate as Number = 0;
    private var _lastHeartRateTime as Number = 0;
    private var _history as Array<Number> = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
    private var _heartRate as Number? = null;
    private var _scale as Float = 1.0;
    private var _xOffset as Number = 0;
    private var _yOffset as Number = 0;
    private var _timeFont as Graphics.FontType = Graphics.FONT_NUMBER_HOT;
    private var _metricFont as Graphics.FontType = Graphics.FONT_SMALL;
    private var _bodyFont as Graphics.FontType = Graphics.FONT_TINY;
    private var _labelFont as Graphics.FontType = Graphics.FONT_XTINY;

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

    private function refreshHistory(now as Number) as Void {
        var hours = Application.Properties.getValue("ChartHours") as Number;
        var duration = new Time.Duration(hours * 3600);
        var iterator = ActivityMonitor.getHeartRateHistory(duration, true);
        var values = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
        var counts = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
        var latest = null;
        var latestTime = 0;
        var sample = iterator.next();
        var count = 0;

        while (sample != null && count < 1500) {
            var rate = sample.heartRate;
            var when = sample.when;
            if (rate != null && when != null && rate != ActivityMonitor.INVALID_HR_SAMPLE && rate > 0) {
                var age = now - when.value();
                if (age >= 0 && age < hours * 3600) {
                    if (latest == null && age <= 600) {
                        latest = rate;
                        latestTime = when.value();
                    }
                    var bucket = 11 - (age * 12 / (hours * 3600));
                    values[bucket] += rate;
                    counts[bucket] += 1;
                }
            }
            sample = iterator.next();
            count += 1;
        }

        for (var i = 0; i < 12; i += 1) {
            if (counts[i] > 0) {
                values[i] = values[i] / counts[i];
            }
        }
        _history = values;
        _heartRate = latest;
        _lastHeartRateTime = latestTime;
        _lastHistoryUpdate = now;
    }

    // Stitch chart: 260x48 SVG viewBox fitted into 228x56 px.
    private function chartX(value as Numeric) as Float {
        return x(CHART_X + value * CHART_UNIT);
    }

    private function chartY(value as Numeric) as Float {
        return y(CHART_Y + value * CHART_UNIT);
    }

    private function drawChart(dc as Dc) as Void {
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
        if (max == 0) {
            centered(dc, 227, 117, _labelFont, "--", ON_SURFACE_VARIANT);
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

        dc.setPenWidth(2);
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
                dc.fillCircle(point[0], point[1], 3.5 * _scale);
                dc.setColor(TERTIARY, Graphics.COLOR_TRANSPARENT);
                dc.drawCircle(point[0], point[1], 3.5 * _scale);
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

    // Icons are drawn around their centre within the Stitch icon box (16 or 14 px).
    private function drawHeart(dc as Dc, cx as Numeric, cy as Numeric) as Void {
        dc.setColor(TERTIARY, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x(cx - 3.5), y(cy - 2), 3.5 * _scale);
        dc.fillCircle(x(cx + 3.5), y(cy - 2), 3.5 * _scale);
        dc.fillPolygon([[x(cx - 6.9), y(cy - 0.8)], [x(cx + 6.9), y(cy - 0.8)], [x(cx), y(cy + 6)]]);
    }

    private function drawWalker(dc as Dc, cx as Numeric, cy as Numeric, color as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(x(cx), y(cy - 5.5), 1.8 * _scale);
        dc.drawLine(x(cx), y(cy - 2.5), x(cx), y(cy + 2.5));
        dc.drawLine(x(cx), y(cy - 0.5), x(cx - 3.5), y(cy + 2));
        dc.drawLine(x(cx), y(cy + 2.5), x(cx - 3.5), y(cy + 6));
        dc.drawLine(x(cx), y(cy + 2.5), x(cx + 3.5), y(cy + 6));
    }

    private function drawFlame(dc as Dc, cx as Numeric, cy as Numeric) as Void {
        dc.setColor(SECONDARY, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([[x(cx + 0.5), y(cy - 6)], [x(cx + 4.5), y(cy + 2.5)], [x(cx), y(cy + 6)],
                        [x(cx - 4.5), y(cy + 2.5)]]);
    }

    private function drawLungs(dc as Dc, cx as Numeric, cy as Numeric) as Void {
        dc.setColor(TERTIARY, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(x(cx), y(cy - 6), x(cx), y(cy));
        dc.drawLine(x(cx), y(cy - 1), x(cx - 3), y(cy + 2));
        dc.drawLine(x(cx), y(cy - 1), x(cx + 3), y(cy + 2));
        dc.drawCircle(x(cx - 4), y(cy + 2.5), 2.8 * _scale);
        dc.drawCircle(x(cx + 4), y(cy + 2.5), 2.8 * _scale);
    }

    // Stitch label row: 14 px icon, 5 px gap, label; the group is centred on the column.
    private function drawMetric(dc as Dc, center as Numeric, label as String, color as Number,
                                value as String, icon as Number) as Void {
        var left = center - (14 + 5 + width(dc, label, _labelFont)) / 2.0;
        dc.setPenWidth(round(1.5 * _scale));
        if (icon == 0) {
            drawWalker(dc, left + 7, 321, color);
        } else if (icon == 1) {
            drawFlame(dc, left + 7, 321);
        } else {
            drawLungs(dc, left + 7, 321);
        }
        text(dc, left + 19, 326, _labelFont, label, color);
        centered(dc, center, 359, _metricFont, value, ON_SURFACE);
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
            centered(dc, 227, 249, _timeFont, time, AOD);
            centered(dc, 227, 287, _bodyFont, dateText, AOD);
            return;
        }

        if (_lastHistoryUpdate == 0 || now - _lastHistoryUpdate >= 300 || now < _lastHistoryUpdate) {
            refreshHistory(now);
        }
        var info = ActivityMonitor.getInfo();
        var profile = UserProfile.getProfile();
        var accent = Application.Properties.getValue("AccentColor") as Number;

        drawRing(dc, accent, info.steps, info.stepGoal);

        // Heart-rate header: 16 px icon, 5 px gap, value, 5 px gap, BPM.
        var currentHeartRate = now - _lastHeartRateTime <= 600 ? _heartRate : null;
        var heartText = number(currentHeartRate);
        var heartWidth = width(dc, heartText, _metricFont);
        var heartLeft = 227 - (16 + 5 + heartWidth + 5 + width(dc, "BPM", _labelFont)) / 2.0;
        drawHeart(dc, heartLeft + 8, 66);
        text(dc, heartLeft + 21, 77, _metricFont, heartText, ON_SURFACE);
        text(dc, heartLeft + 26 + heartWidth, 71, _labelFont, "BPM", TERTIARY);
        drawChart(dc);

        // Time row: digits and seconds are top-aligned with a 5 px gap, centred as a group.
        var showSeconds = Application.Properties.getValue("ShowSeconds") as Boolean;
        var timeWidth = width(dc, time, _timeFont);
        if (showSeconds) {
            var seconds = clock.sec.format("%02d");
            var timeLeft = 227 - (timeWidth + 5 + width(dc, seconds, _metricFont)) / 2.0;
            text(dc, timeLeft, 249, _timeFont, time, ON_SURFACE);
            text(dc, timeLeft + timeWidth + 5, 190, _metricFont, seconds, accent);
        } else {
            centered(dc, 227, 249, _timeFont, time, ON_SURFACE);
        }
        centered(dc, 227, 287, _bodyFont, dateText, ON_SURFACE_VARIANT);

        drawMetric(dc, 139.5, "STEPS", accent, number(info.steps), 0);
        drawMetric(dc, 227, "KCAL", SECONDARY, number(info.calories), 1);
        drawMetric(dc, 314.5, "VO2", TERTIARY, number(profile.vo2maxRunning), 2);
    }

    function onSettingsChanged() as Void {
        _lastHistoryUpdate = 0;
    }

    function onExitSleep() as Void {
        _sleeping = false;
    }

    function onEnterSleep() as Void {
        _sleeping = true;
    }
}
