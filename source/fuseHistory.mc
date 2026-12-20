import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Lang;
import Toybox.Math;
import Toybox.SensorHistory;
import Toybox.Time;

// Chart sources (TopChart/BottomChart setting): 0 heart rate, 1 body battery, 2 stress, 3 SpO2,
// 4 elevation (m), 5 load ratio per day, 6 temperature (C), 7 steps per day; 5 and 7 cover 7 days
// (steps as bars, load ratio as a line).
// Connect IQ has no training load API, so the load ratio is an acute:chronic ratio of daily
// intensity minutes (moderate + 2 x vigorous, as Garmin counts them): last 7 days / weekly average
// of the last 28. The watch keeps 7 days, so daily scores are saved in Application.Storage ("d").
// Devices keep only about 4 h of sensor history, so line sources also save 20-minute slot
// averages in Application.Storage ("h" + source); the 12 h window fills from those over time.
// Values are bucket averages oldest first; null marks a bucket with no samples.
class fuseHistory {
    private const SLOT = 1200;
    private const KEEP = 36;
    var values as Array<Float?> = [];
    var latest as Float? = null;
    var latestTime as Number = 0;
    // Load ratio only: days of scores still needed before today's ratio exists.
    var daysLeft as Number = 0;

    private var _source as Number = -1;
    private var _hours as Number = 0;
    private var _updated as Number = 0;
    private var _scan as ActivityMonitor.HeartRateIterator or SensorHistory.SensorHistoryIterator or Null = null;
    private var _start as Number = 0;
    private var _slots as Dictionary<Number, Array<Float>> = {};
    private var _oldestSlot as Number = 0;
    private var _latest as Float? = null;
    private var _latestTime as Number = 0;

    function initialize() {
    }

    // History can hold thousands of samples (dense during activities), so one scan is spread over
    // several updates, at most 1000 samples each, to stay under the watchdog limit.
    function update(source as Number, hours as Number, now as Number) as Void {
        if (source != _source || hours != _hours) {
            _source = source;
            _hours = hours;
            _updated = 0;
            _scan = null;
            values = [];
            latest = null;
        }
        if (_scan == null && (_updated == 0 || now - _updated >= (source == 7 ? 60 : 300) || now < _updated)) {
            _updated = now;
            if (source == 5) {
                readRatio(now);
                return;
            }
            if (source == 7) {
                readSteps(now);
                return;
            }
            _scan = iterator(source, new Time.Duration(hours * 3600));
            _start = now;
            _slots = {};
            _oldestSlot = now / SLOT;
            _latest = null;
            _latestTime = 0;
        }
        if (_scan != null) {
            scan();
        }
    }

    private function iterator(source as Number, period as Time.Duration)
            as ActivityMonitor.HeartRateIterator or SensorHistory.SensorHistoryIterator or Null {
        if (source == 0) {
            return ActivityMonitor.getHeartRateHistory(period, true);
        }
        var options = {:period => period, :order => SensorHistory.ORDER_NEWEST_FIRST};
        if (source == 1 && SensorHistory has :getBodyBatteryHistory) { return SensorHistory.getBodyBatteryHistory(options); }
        if (source == 2 && SensorHistory has :getStressHistory) { return SensorHistory.getStressHistory(options); }
        if (source == 3 && SensorHistory has :getOxygenSaturationHistory) { return SensorHistory.getOxygenSaturationHistory(options); }
        if (source == 4 && SensorHistory has :getElevationHistory) { return SensorHistory.getElevationHistory(options); }
        if (source == 6 && SensorHistory has :getTemperatureHistory) { return SensorHistory.getTemperatureHistory(options); }
        return null;
    }

    private function scan() as Void {
        var window = _hours * 3600;
        for (var count = 0; count < 1000; count += 1) {
            var value = null;
            var when = null;
            if (_scan instanceof ActivityMonitor.HeartRateIterator) {
                var sample = _scan.next();
                if (sample == null) { finish(); return; }
                var rate = sample.heartRate;
                if (rate != null && rate != ActivityMonitor.INVALID_HR_SAMPLE && rate > 0) { value = rate.toFloat(); }
                when = sample.when;
            } else {
                var sample = (_scan as SensorHistory.SensorHistoryIterator).next();
                if (sample == null) { finish(); return; }
                if (sample.data != null) { value = (sample.data as Numeric).toFloat(); }
                when = sample.when;
            }
            if (value != null && when != null) {
                var age = _start - when.value();
                if (age >= window) { finish(); return; }
                if (age >= 0) {
                    if (_latest == null) {
                        _latest = value;
                        _latestTime = when.value();
                    }
                    var slot = when.value() / SLOT;
                    if (slot < _oldestSlot) { _oldestSlot = slot; }
                    var entry = _slots[slot];
                    if (entry == null) {
                        _slots[slot] = [value, 1.0];
                    } else {
                        entry[0] += value;
                        entry[1] += 1.0;
                    }
                }
            }
        }
    }

    // Merges the scan into the saved slots: the scan wins for slots it fully covers. The oldest
    // scanned slot may be cut off by the window or the device history, so a saved copy wins there.
    private function finish() as Void {
        var key = "h" + _source;
        var saved = Application.Storage.getValue(key) as Dictionary<Number, Array<Float>>?;
        var first = _start / SLOT - KEEP;
        if (saved != null) {
            var slots = saved.keys();
            for (var i = 0; i < slots.size(); i += 1) {
                var slot = slots[i] as Number;
                if (slot > first && slot <= _oldestSlot) {
                    _slots[slot] = saved[slot] as Array<Float>;
                }
            }
        }
        var keys = _slots.keys();
        for (var i = 0; i < keys.size(); i += 1) {
            if ((keys[i] as Number) <= first) { _slots.remove(keys[i]); }
        }
        Application.Storage.setValue(key, _slots as Dictionary<Application.Storage.KeyType, Application.Storage.ValueType>);

        var window = _hours * 3600;
        var sums = new Array<Float?>[12];
        var counts = new Array<Float?>[12];
        keys = _slots.keys();
        for (var i = 0; i < keys.size(); i += 1) {
            var age = _start - (keys[i] as Number) * SLOT - SLOT / 2;
            if (age < 0) { age = 0; }
            if (age < window) {
                var bucket = 11 - age * 12 / window;
                var entry = _slots[keys[i]] as Array<Float>;
                sums[bucket] = (sums[bucket] == null ? 0.0 : sums[bucket] as Float) + entry[0];
                counts[bucket] = (counts[bucket] == null ? 0.0 : counts[bucket] as Float) + entry[1];
            }
        }
        var result = new Array<Float?>[12];
        for (var i = 0; i < 12; i += 1) {
            if (counts[i] != null) { result[i] = (sums[i] as Float) / (counts[i] as Float); }
        }
        _slots = {};
        values = result;
        latest = _latest;
        latestTime = _latestTime;
        _scan = null;
    }

    // ActivityMonitor.getHistory holds up to 7 previous days, newest first; today comes from Info.
    private function readSteps(now as Number) as Void {
        var days = ActivityMonitor.getHistory();
        var result = new Array<Float?>[7];
        for (var i = 0; i < 6 && i < days.size(); i += 1) {
            result[5 - i] = toFloat(days[i].steps);
        }
        result[6] = toFloat(ActivityMonitor.getInfo().steps);
        values = result;
        latest = result[6];
        latestTime = now;
    }

    // Load ratio for each of the last 7 days. A day's ratio needs all 7 acute days and at least
    // 14 of the 28 chronic days saved; until then it is null ("--").
    private function readRatio(now as Number) as Void {
        var scores = Application.Storage.getValue("d") as Dictionary<Number, Float>?;
        if (scores == null) { scores = {}; }
        var today = dayIndex(Time.today());
        var changed = false;
        var days = ActivityMonitor.getHistory();
        for (var i = 0; i <= days.size(); i += 1) {
            var day = i < days.size() ? days[i].startOfDay : Time.today();
            var score = load(i < days.size() ? days[i].activeMinutes : ActivityMonitor.getInfo().activeMinutesDay);
            if (day != null && score != null && scores[dayIndex(day)] != score) {
                scores[dayIndex(day)] = score;
                changed = true;
            }
        }
        var keys = scores.keys();
        for (var i = 0; i < keys.size(); i += 1) {
            if ((keys[i] as Number) <= today - 35) {
                scores.remove(keys[i]);
                changed = true;
            }
        }
        if (changed) {
            Application.Storage.setValue("d", scores as Dictionary<Application.Storage.KeyType, Application.Storage.ValueType>);
        }

        var result = new Array<Float?>[7];
        for (var i = 0; i < 7; i += 1) {
            var day = today - 6 + i;
            var acute = 0.0;
            var acuteDays = 0;
            var chronic = 0.0;
            var chronicDays = 0;
            for (var d = day - 27; d <= day; d += 1) {
                var score = scores[d];
                if (score != null) {
                    chronic += score;
                    chronicDays += 1;
                    if (d > day - 7) {
                        acute += score;
                        acuteDays += 1;
                    }
                }
            }
            if (acuteDays == 7 && chronicDays >= 14 && chronic > 0) {
                result[i] = acute / (chronic * 7 / chronicDays);
            }
        }
        var saved = 0;
        for (var d = today - 27; d <= today; d += 1) {
            if (scores[d] != null) { saved += 1; }
        }
        daysLeft = saved >= 14 ? 0 : 14 - saved;
        values = result;
        latest = result[6];
        latestTime = now;
    }

    // Local days: startOfDay is local midnight, so rounding keeps one index per day across DST.
    private function dayIndex(moment as Time.Moment) as Number {
        return Math.round(moment.value() / 86400.0).toNumber();
    }

    private function load(minutes as ActivityMonitor.ActiveMinutes?) as Float? {
        if (minutes == null || minutes.moderate == null || minutes.vigorous == null) { return null; }
        return (minutes.moderate + 2 * minutes.vigorous).toFloat();
    }

    private function toFloat(value as Number?) as Float? {
        return value != null ? value.toFloat() : null;
    }
}
