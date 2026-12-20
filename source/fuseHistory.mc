import Toybox.ActivityMonitor;
import Toybox.Lang;
import Toybox.SensorHistory;
import Toybox.Time;

// Chart sources (TopChart/BottomChart setting): 0 heart rate, 1 body battery, 2 stress, 3 SpO2,
// 4 elevation (m), 5 pressure (Pa), 6 temperature (C), 7 steps per day for the last 7 days.
// Values are bucket averages oldest first; null marks a bucket with no samples.
class fuseHistory {
    var values as Array<Float?> = [];
    var latest as Float? = null;
    var latestTime as Number = 0;

    private var _source as Number = -1;
    private var _hours as Number = 0;
    private var _updated as Number = 0;
    private var _scan as ActivityMonitor.HeartRateIterator or SensorHistory.SensorHistoryIterator or Null = null;
    private var _start as Number = 0;
    private var _sums as Array<Float> = [];
    private var _counts as Array<Number> = [];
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
            if (source == 7) {
                readSteps(now);
                return;
            }
            _scan = iterator(source, new Time.Duration(hours * 3600));
            _start = now;
            _sums = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
            _counts = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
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
        if (source == 5 && SensorHistory has :getPressureHistory) { return SensorHistory.getPressureHistory(options); }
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
                    var bucket = 11 - age * 12 / window;
                    _sums[bucket] += value;
                    _counts[bucket] += 1;
                }
            }
        }
    }

    private function finish() as Void {
        var result = new Array<Float?>[12];
        for (var i = 0; i < 12; i += 1) {
            if (_counts[i] > 0) { result[i] = _sums[i] / _counts[i]; }
        }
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
            var steps = days[i].steps;
            if (steps != null) { result[5 - i] = steps.toFloat(); }
        }
        var today = ActivityMonitor.getInfo().steps;
        result[6] = today != null ? today.toFloat() : null;
        values = result;
        latest = result[6];
        latestTime = now;
    }
}
