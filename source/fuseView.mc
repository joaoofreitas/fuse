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
    private const OUTLINE = 0x8C928D;
    private const AOD = 0x777777;
    private const RING_START = 240.97;
    private const RING_SWEEP = 302.2;
    // Stitch chart 260x48 viewBox stretched to 300x42 px.
    private const CHART_X = 77;
    private const CHART_UNIT_X = 1.1538;
    private const CHART_UNIT_Y = 0.875;
    // Per chart source (see fuseHistory): smallest y range in source units, so flat data stays flat.
    private const CHART_SPAN = [20, 20, 20, 10, 20, 0.6, 4];

    private var _sleeping as Boolean = false;
    private var _chartTop as Number = 104;
    private var _topHistory as fuseHistory = new fuseHistory();
    private var _bottomHistory as fuseHistory = new fuseHistory();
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

    private function width(dc as Dc, value as String, font as Graphics.FontType) as Float {
        return dc.getTextWidthInPixels(value, font) / _scale;
    }

    private function configuredColor(key as String, fallback as Number) as Number {
        var color = Application.Properties.getValue(key) as Number;
        return color == 0 ? fallback : color;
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

    private function chartX(value as Numeric) as Float {
        return x(CHART_X + value * CHART_UNIT_X);
    }

    private function chartY(value as Numeric) as Float {
        return y(_chartTop + value * CHART_UNIT_Y);
    }

    // Scales each RGB channel; the chart fill and reference line are dim shades of the chart colour.
    private function shade(color as Number, percent as Number) as Number {
        return (((color >> 16) * percent / 100) << 16) | ((((color >> 8) & 0xFF) * percent / 100) << 8)
               | ((color & 0xFF) * percent / 100);
    }

    // Line chart over the window (bars for daily steps) with an optional dashed reference line.
    private function drawChart(dc as Dc, top as Number, values as Array<Float?>, reference as Numeric?,
                               span as Numeric, bars as Boolean, color as Number) as Void {
        _chartTop = top;
        dc.setPenWidth(1);
        dc.setColor(GRID, Graphics.COLOR_TRANSPARENT);
        for (var line = 0; line < 4; line += 1) {
            dc.drawLine(chartX(0), chartY(10 + line * 12), chartX(260), chartY(10 + line * 12));
        }

        var count = values.size();
        var min = null;
        var max = null;
        for (var i = 0; i < count; i += 1) {
            var value = values[i];
            if (value != null) {
                if (min == null || value < min) { min = value; }
                if (max == null || value > max) { max = value; }
            }
        }
        if (min == null || max == null) {
            centered(dc, 227, top + 28, _labelFont, "--", ON_SURFACE_VARIANT);
            return;
        }
        if (reference != null) {
            if (reference < min) { min = reference; }
            if (reference > max) { max = reference; }
        }
        if (bars) {
            min = 0;
            if (max <= 0) { max = 1; }
        } else if (max - min < span) {
            var middle = (max + min) / 2.0;
            min = middle - span / 2.0;
            max = middle + span / 2.0;
        }

        if (bars) {
            var slot = 240.0 / count;
            for (var j = 0; j < count; j += 1) {
                var value = values[j];
                if (value != null && value > 0) {
                    // Today is the last bar; earlier days are dimmed.
                    dc.setColor(j == count - 1 ? color : shade(color, 50), Graphics.COLOR_TRANSPARENT);
                    var left = round(chartX(10 + slot * j + slot * 0.2));
                    var barTop = round(chartY(46 - value * 36 / max));
                    dc.fillRectangle(left, barTop, round(chartX(10 + slot * j + slot * 0.8)) - left,
                                     round(chartY(46)) - barTop);
                }
            }
        } else {
            drawLine(dc, values, min, max, color);
        }

        // Stitch reference line: 3 on / 4 off, chart colour at 70%.
        if (reference != null) {
            var referenceY = chartY(bars ? 46 - reference * 36 / max : 40 - (reference - min) * 34 / (max - min));
            dc.setPenWidth(1);
            dc.setColor(shade(color, 70), Graphics.COLOR_TRANSPARENT);
            for (var d = 10; d < 250; d += 7) {
                dc.drawLine(chartX(d), referenceY, chartX(d + 3 < 250 ? d + 3 : 250), referenceY);
            }
        }
    }

    private function drawLine(dc as Dc, values as Array<Float?>, min as Numeric, max as Numeric,
                              color as Number) as Void {
        var count = values.size();
        var points = new [count];
        for (var j = 0; j < count; j += 1) {
            var value = values[j];
            if (value != null) {
                points[j] = [chartX(10 + j * 240.0 / (count - 1)), chartY(40 - (value - min) * 34 / (max - min))];
            }
        }

        dc.setColor(shade(color, 17), Graphics.COLOR_TRANSPARENT);
        var start = -1;
        for (var k = 0; k <= count; k += 1) {
            if (k < count && points[k] != null) {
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

        dc.setPenWidth(3);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        for (var m = 1; m < count; m += 1) {
            if (points[m] != null && points[m - 1] != null) {
                var a = points[m - 1] as Array<Float>;
                var b = points[m] as Array<Float>;
                dc.drawLine(a[0], a[1], b[0], b[1]);
            }
        }
        // The newest bucket gets a dot to mark "now"; a sample with no neighbours gets a small one,
        // since no line segment shows it.
        for (var n = 0; n < count; n += 1) {
            if (points[n] != null) {
                var point = points[n] as Array<Float>;
                if (n == count - 1) {
                    dc.fillCircle(point[0], point[1], 4.5 * _scale);
                } else if ((n == 0 || points[n - 1] == null) && points[n + 1] == null) {
                    dc.fillCircle(point[0], point[1], 2 * _scale);
                }
            }
        }
    }

    // Chart header for a source: [icon, value, unit].
    private function chartHeader(source as Number, history as fuseHistory, info as ActivityMonitor.Info,
                                 now as Number) as Array<String> {
        var value = history.latest;
        var statute = false;
        if (source == 0) {
            if (now - history.latestTime > 600) { value = null; }
            return [Icons.HEART, rounded(value), "BPM"];
        }
        if (source == 1) { return [Icons.BODY_BATTERY, rounded(value), "BODY BATT"]; }
        if (source == 2) { return [Icons.STRESS, rounded(value), "STRESS"]; }
        if (source == 3) { return [Icons.SPO2, value == null ? "--" : rounded(value) + "%", "SPO2"]; }
        if (source == 4) {
            statute = System.getDeviceSettings().elevationUnits == System.UNIT_STATUTE;
            return [Icons.ELEVATION, rounded(value != null && statute ? value * 3.28084 : value), statute ? "FT" : "M"];
        }
        if (source == 5) { return [Icons.LOAD, value == null ? "--" : value.format("%.2f"), "LOAD RATIO"]; }
        if (source == 6) {
            statute = System.getDeviceSettings().temperatureUnits == System.UNIT_STATUTE;
            return [Icons.TEMPERATURE, rounded(value != null && statute ? value * 1.8 + 32 : value),
                    statute ? "\u00b0F" : "\u00b0C"];
        }
        return [Icons.STEPS, number(info.steps), "STEPS"];
    }

    private function rounded(value as Numeric?) as String {
        return number(value == null ? null : Math.round(value).toNumber());
    }

    private function number(value as Number?) as String {
        if (value == null) { return "--"; }
        if (value >= 1000000) { return (value / 1000000).format("%d") + "M"; }
        if (value >= 100000) { return (value / 1000).format("%d") + "K"; }
        if (value < 1000) { return value.format("%d"); }
        return (value / 1000).format("%d") + "," + (value % 1000).format("%03d");
    }

    // Ring setting values: 0 off, 1 steps, 2 floors, 3 weekly intensity minutes (moderate + 2 x vigorous),
    // 4 body battery, 5 watch battery. Returns [progress 0..1 or null, icon].
    private function ringGoal(id as Number, info as ActivityMonitor.Info) as Array {
        var value = null;
        var goal = 100;
        var glyph = Icons.BATTERY_FULL;
        if (id == 1) {
            value = info.steps;
            goal = info.stepGoal;
            glyph = Icons.STEPS;
        } else if (id == 2) {
            value = info.floorsClimbed;
            goal = info.floorsClimbedGoal;
            glyph = Icons.FLOORS;
        } else if (id == 3) {
            var week = info.activeMinutesWeek;
            if (week != null) { value = week.moderate + 2 * week.vigorous; }
            goal = info.activeMinutesWeekGoal;
            glyph = Icons.ACTIVE_MINUTES;
        } else if (id == 4) {
            if (SensorHistory has :getBodyBatteryHistory) {
                var sample = SensorHistory.getBodyBatteryHistory({:period => 1}).next();
                if (sample != null && sample.data != null) { value = sample.data; }
            }
            glyph = Icons.BODY_BATTERY;
        } else {
            value = System.getSystemStats().battery;
        }
        if (value == null || goal == null || goal <= 0) { return [null, glyph]; }
        var progress = value.toFloat() / goal;
        return [progress > 1.0 ? 1.0 : (progress < 0.0 ? 0.0 : progress), glyph];
    }

    private function drawRing(dc as Dc, accent as Number, ring as Number, info as ActivityMonitor.Info) as Void {
        dc.setPenWidth(1);
        dc.setColor(TICK, Graphics.COLOR_TRANSPARENT);
        for (var hour = 0; hour < 12; hour += 1) {
            var angle = Math.PI * hour / 6;
            var sin = Math.sin(angle);
            var cos = Math.cos(angle);
            dc.drawLine(x(227 + 213 * sin), y(227 - 213 * cos), x(227 + 221 * sin), y(227 - 221 * cos));
        }

        if (ring == 0) { return; }
        dc.setPenWidth(round(3 * _scale));
        dc.setColor(TRACK, Graphics.COLOR_TRANSPARENT);
        dc.drawArc(x(227), y(227), 221 * _scale, Graphics.ARC_CLOCKWISE, RING_START, RING_START - RING_SWEEP);
        var goal = ringGoal(ring, info);
        var progress = goal[0] as Float?;
        if (progress != null && progress > 0) {
            dc.setColor(accent, Graphics.COLOR_TRANSPARENT);
            dc.drawArc(x(227), y(227), 221 * _scale, Graphics.ARC_CLOCKWISE, RING_START,
                       RING_START - RING_SWEEP * progress);
        }

        // Ring legend in the gap at 6 o'clock: 20 px icon, 5 px gap, percent; max r 202, 18 px below the
        // bottom zone.
        var percent = progress == null ? "--" : (progress * 100).toNumber().format("%d") + "%";
        var left = 227 - (20 + 5 + width(dc, percent, _widgetLabelFont)) / 2.0;
        icon(dc, left, 422 - 16, _smallIconFont, 20, goal[1] as String, OUTLINE);
        text(dc, left + 25, 422, _widgetLabelFont, percent, OUTLINE);
    }

    // Icon glyphs fill a size x size box whose top-left is (left, top).
    private function icon(dc as Dc, left as Numeric, top as Numeric, font as Graphics.FontType, size as Number,
                          glyph as String, color as Number) as Void {
        text(dc, left, top + size, font, glyph, color);
    }

    // Metric slot setting values: 0 steps, 1 kcal, 2 VO2, 3 floors, 4 distance, 5 active minutes,
    // 6 stress, 7 recovery hours, 8 watch battery, 9 body battery, 10 none (skipped in drawZone).
    // Returns [label, value, icon].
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

    // Label row: 20 px icon, 5 px gap, label, centred on the column; value centred below or above.
    private function drawMetric(dc as Dc, center as Numeric, baseline as Numeric, valueBaseline as Numeric,
                                label as String, color as Number, valueColor as Number,
                                value as String, glyph as String) as Void {
        var left = center - (20 + 5 + width(dc, label, _widgetLabelFont)) / 2.0;
        icon(dc, left, baseline - 16, _smallIconFont, 20, glyph, color);
        text(dc, left + 25, baseline, _widgetLabelFont, label, color);
        centered(dc, center, valueBaseline, _widgetValueFont, value, valueColor);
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

        // Date below (default) or above the time; the 164-296 block keeps its size and spacing.
        // Without the date, the 95 px digits (baseline 275) sit on the screen centre.
        var showDate = Application.Properties.getValue("ShowDate") as Boolean;
        var dateAbove = Application.Properties.getValue("DateAbove") as Boolean;
        var timeBaseline = showDate ? (dateAbove ? 296 : 258) : 275;
        var dateBaseline = dateAbove ? 184 : 296;

        if (_sleeping) {
            // AMOLED burn-in: Garmin recommends moving static content up to 4 px each minute.
            var dx = (clock.min % 3 - 1) * 4;
            var dy = (clock.min / 3 % 3 - 1) * 4;
            centered(dc, 227 + dx, timeBaseline + dy, _timeFont, time, AOD);
            if (showDate) { centered(dc, 227 + dx, dateBaseline + dy, _bodyFont, dateText, AOD); }
            return;
        }

        var info = ActivityMonitor.getInfo();
        var profile = UserProfile.getProfile();
        var accent = Application.Properties.getValue("AccentColor") as Number;

        drawRing(dc, configuredColor("RingColor", accent), Application.Properties.getValue("Ring") as Number, info);

        drawZone(dc, true, now, info, profile, accent);

        // Time row: digits are centred; seconds hang off the right, top-aligned with a 6 px gap.
        centered(dc, 227, timeBaseline, _timeFont, time, configuredColor("TimeColor", ON_SURFACE));
        if (Application.Properties.getValue("ShowSeconds") as Boolean) {
            text(dc, 227 + width(dc, time, _timeFont) / 2.0 + 6, timeBaseline - 66, _metricFont,
                 clock.sec.format("%02d"), accent);
        }
        // Date row: date centred under the time digits; dot and 28 px alarm icon hang off the right
        // with 12 px gaps. Next-alarm time has no Connect IQ API.
        if (showDate) {
            centered(dc, 227, dateBaseline, _bodyFont, dateText, configuredColor("DateColor", ON_SURFACE_VARIANT));
        }
        if (showDate && System.getDeviceSettings().alarmCount > 0) {
            var dotLeft = 227 + width(dc, dateText, _bodyFont) / 2.0 + 12;
            text(dc, dotLeft, dateBaseline, _bodyFont, "\u00b7", OUTLINE);
            icon(dc, dotLeft + width(dc, "\u00b7", _bodyFont) + 12, dateBaseline - 24, _iconFont, 28, Icons.ALARM,
                 SECONDARY);
        }

        drawZone(dc, false, now, info, profile, accent);
    }

    // A zone is the area above the time (top) or below the date (bottom). It shows either three
    // metric widgets or one chart; both mirror around the time so they follow the ring.
    private function drawZone(dc as Dc, top as Boolean, now as Number, info as ActivityMonitor.Info,
                              profile as UserProfile.Profile, accent as Number) as Void {
        var key = top ? "Top" : "Bottom";
        var zone = Application.Properties.getValue(key + "Zone") as Number;
        if (zone == 2) { return; }
        if (zone == 1) {
            var source = Application.Properties.getValue(key + "Chart") as Number;
            var history = top ? _topHistory : _bottomHistory;
            history.update(source, Application.Properties.getValue("ChartHours") as Number, now);
            // Header: 28 px icon, 6 px gap, value, 6 px gap, unit on one baseline; above or below the chart.
            var header = chartHeader(source, history, info, now);
            var color = Application.Properties.getValue("ChartColor") as Number;
            var baseline = top ? 92 : 384;
            var valueWidth = width(dc, header[1], _metricFont);
            var left = 227 - (28 + 6 + valueWidth + 6 + width(dc, header[2], _labelFont)) / 2.0;
            icon(dc, left, baseline - 28, _iconFont, 28, header[0], color);
            text(dc, left + 34, baseline, _metricFont, header[1], configuredColor("DataColor", ON_SURFACE));
            text(dc, left + 40 + valueWidth, baseline, _labelFont, header[2], color);
            if (source == 5 && history.latest == null && history.daysLeft > 0) {
                centered(dc, 227, (top ? 104 : 308) + 28, _labelFont,
                         "READY IN " + history.daysLeft + (history.daysLeft == 1 ? " DAY" : " DAYS"), ON_SURFACE_VARIANT);
            } else if (source == 7) {
                drawChart(dc, top ? 104 : 308, history.values, info.stepGoal, 0, true, color);
            } else {
                // Reference line: resting heart rate, or a balanced load ratio of 1.0.
                var reference = source == 0 ? profile.restingHeartRate : (source == 5 ? 1.0 : null);
                drawChart(dc, top ? 104 : 308, history.values, reference, CHART_SPAN[source], false, color);
            }
            return;
        }

        // Outer columns sit 32 px nearer the time so the row follows the ring. The top row puts
        // values above labels, mirroring the bottom row.
        var columns = [119, 227, 335];
        var colors = [accent, SECONDARY, TERTIARY];
        var metricColor = Application.Properties.getValue("MetricColor") as Number;
        var valueColor = configuredColor("DataColor", ON_SURFACE);
        for (var slot = 0; slot < 3; slot += 1) {
            var id = Application.Properties.getValue(key + (slot + 1)) as Number;
            if (id == 10) { continue; }
            var shown = metric(id, info, profile);
            var outer = slot == 1 ? 0 : 32;
            var color = metricColor == 0 ? colors[slot] : metricColor;
            if (top) {
                drawMetric(dc, columns[slot], 118 + outer, 92 + outer, shown[0], color, valueColor, shown[1], shown[2]);
            } else {
                drawMetric(dc, columns[slot], 356 - outer, 388 - outer, shown[0], color, valueColor, shown[1], shown[2]);
            }
        }
    }

    function onExitSleep() as Void {
        _sleeping = false;
    }

    function onEnterSleep() as Void {
        _sleeping = true;
    }
}
