package lk.gunathilakamotors.garagedesk.service;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.LocalTime;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import lk.gunathilakamotors.garagedesk.common.ApiException;
import lk.gunathilakamotors.garagedesk.common.Check;
import lk.gunathilakamotors.garagedesk.common.CurrentUser;
import lk.gunathilakamotors.garagedesk.common.Sql;
import lk.gunathilakamotors.garagedesk.config.AppProperties;
import lk.gunathilakamotors.garagedesk.dto.Requests;

/**
 * Booking rules set by the owner (opening hours, bays, slot length, how far ahead) and the free slots they give.
 *
 * A slot is free when fewer vehicles than there are bays are booked over it. Booked means:
 * appointments that are Requested, Proposed or Confirmed, plus job cards that are not Delivered
 * (an appointment that has Arrived became a job card, so it is counted once).
 */
@Service
public class BookingService {

    public static final String[] DAY_NAMES = {"Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"};

    private final Sql sql;
    private final AppProperties props;
    private final AuditService audit;

    public BookingService(Sql sql, AppProperties props, AuditService audit) {
        this.sql = sql;
        this.props = props;
        this.audit = audit;
    }

    public ZoneId zone() {
        return ZoneId.of(props.timezone());
    }

    public LocalDate today() {
        return LocalDate.now(zone());
    }

    /* ---------- settings ---------- */

    public Map<String, Object> settings() {
        Map<String, Object> s = sql.one("""
                SELECT bookings_enabled AS enabled, bays, slot_minutes AS "slotMinutes", booking_lead_hours AS "leadHours",
                       booking_days_ahead AS "daysAhead", max_open_requests AS "maxOpenRequests"
                  FROM garage_settings WHERE id = 1""");
        Map<String, Object> out = s == null ? new LinkedHashMap<>(Map.of("enabled", false, "bays", 1, "slotMinutes", 60,
                "leadHours", 2, "daysAhead", 30, "maxOpenRequests", 3)) : new LinkedHashMap<>(s);
        out.put("hours", hours());
        out.put("closedDates", sql.list("""
                SELECT date::text AS date, reason FROM closed_dates WHERE date >= :today ORDER BY date""", "today", today()));
        return out;
    }

    public List<Map<String, Object>> hours() {
        List<Map<String, Object>> rows = sql.list("""
                SELECT weekday, is_open AS open, to_char(opens, 'HH24:MI') AS opens, to_char(closes, 'HH24:MI') AS closes
                  FROM opening_hours ORDER BY weekday""");
        for (Map<String, Object> r : rows) r.put("day", DAY_NAMES[((Number) r.get("weekday")).intValue() - 1]);
        return rows;
    }

    @Transactional
    public Map<String, Object> update(Requests.BookingSettings b, CurrentUser user) {
        if (sql.value("SELECT true FROM garage_settings WHERE id = 1", Boolean.class) == null)
            throw ApiException.conflict("Set up the garage first");
        Map<String, Object> c = Sql.cols();
        if (b.bays() != null) c.put("bays", Check.integer(b.bays(), "Bays", 1, 50));
        if (b.slotMinutes() != null) c.put("slot_minutes", Check.integer(b.slotMinutes(), "Slot length", 15, 240));
        if (b.leadHours() != null) c.put("booking_lead_hours", Check.integer(b.leadHours(), "Notice needed", 0, 168));
        if (b.daysAhead() != null) c.put("booking_days_ahead", Check.integer(b.daysAhead(), "Days ahead", 1, 180));
        if (b.maxOpenRequests() != null) c.put("max_open_requests", Check.integer(b.maxOpenRequests(), "Open requests per customer", 1, 20));
        if (b.hours() != null) {
            for (Requests.DayHours d : b.hours()) {
                if (d == null || d.weekday() == null) throw ApiException.badRequest("Weekday is required");
                int day = Check.integer(d.weekday(), "Weekday", 1, 7);
                LocalTime opens = Check.time(d.opens() == null ? "08:00" : d.opens(), "Opens");
                LocalTime closes = Check.time(d.closes() == null ? "17:00" : d.closes(), "Closes");
                if (!closes.isAfter(opens)) throw ApiException.badRequest(DAY_NAMES[day - 1] + ": closing time must be after opening time");
                sql.update("UPDATE opening_hours SET is_open = :o, opens = :a, closes = :b WHERE weekday = :d",
                        "o", Boolean.TRUE.equals(d.open()), "a", opens, "b", closes, "d", day);
            }
        }
        if (b.enabled() != null) {
            if (b.enabled()) {
                Integer open = sql.value("SELECT count(*)::int FROM opening_hours WHERE is_open", Integer.class);
                if (open == null || open == 0) throw ApiException.badRequest("Set the opening hours before turning on customer booking");
            }
            c.put("bookings_enabled", b.enabled());
        }
        if (!c.isEmpty()) {
            List<String> sets = new ArrayList<>();
            Object[] kv = new Object[c.size() * 2];
            int i = 0;
            for (Map.Entry<String, Object> e : c.entrySet()) {
                sets.add(e.getKey() + " = :" + e.getKey());
                kv[i++] = e.getKey();
                kv[i++] = e.getValue();
            }
            sql.update("UPDATE garage_settings SET " + String.join(", ", sets) + ", updated_at = now() WHERE id = 1", kv);
        }
        audit.log(user.id(), user.name(), "booking.settings", c.toString());
        return settings();
    }

    @Transactional
    public Map<String, Object> addClosedDate(LocalDate date, String reason, CurrentUser user) {
        if (date == null) throw ApiException.badRequest("Date is required");
        sql.update("""
                INSERT INTO closed_dates (date, reason) VALUES (:d, :r)
                ON CONFLICT (date) DO UPDATE SET reason = EXCLUDED.reason""",
                "d", date, "r", orEmpty(Check.text(reason, "Reason", false, 120)));
        audit.log(user.id(), user.name(), "booking.closed-date", date.toString());
        return settings();
    }

    @Transactional
    public Map<String, Object> removeClosedDate(LocalDate date, CurrentUser user) {
        sql.update("DELETE FROM closed_dates WHERE date = :d", "d", date);
        audit.log(user.id(), user.name(), "booking.open-date", String.valueOf(date));
        return settings();
    }

    /* ---------- availability ---------- */

    /** Booked intervals on a day as [startMinute, endMinute) pairs, optionally leaving out one appointment. */
    List<int[]> bookedIntervals(LocalDate date, UUID exceptAppointment) {
        List<int[]> out = new ArrayList<>();
        for (Map<String, Object> r : sql.list("""
                SELECT (extract(hour FROM start_time) * 60 + extract(minute FROM start_time))::int AS s, minutes::int AS m
                  FROM appointments
                 WHERE date = :d AND status IN ('Requested', 'Proposed', 'Confirmed')
                   AND (CAST(:x AS uuid) IS NULL OR id <> CAST(:x AS uuid))
                UNION ALL
                SELECT (extract(hour FROM start_time) * 60 + extract(minute FROM start_time))::int, ceil(hours * 60)::int
                  FROM jobs WHERE date = :d AND status <> 'Delivered'""", "d", date, "x", exceptAppointment)) {
            int s = ((Number) r.get("s")).intValue();
            out.add(new int[] {s, s + ((Number) r.get("m")).intValue()});
        }
        return out;
    }

    /** How many vehicles are booked at the busiest moment of [start, start + minutes). */
    static int peakLoad(List<int[]> booked, int start, int minutes) {
        int end = start + minutes, peak = 0;
        // The load only rises at interval starts, so checking each start inside the window is enough.
        List<Integer> points = new ArrayList<>(List.of(start));
        for (int[] b : booked) if (b[0] > start && b[0] < end) points.add(b[0]);
        for (int p : points) {
            int load = 0;
            for (int[] b : booked) if (b[0] <= p && b[1] > p) load++;
            peak = Math.max(peak, load);
        }
        return peak;
    }

    /**
     * Slots on a day. forCustomer applies the customer rules (booking on, notice, days ahead);
     * staff see every slot in opening hours with how many bays are free.
     */
    public Map<String, Object> availability(LocalDate date, Integer minutes, boolean forCustomer) {
        if (date == null) throw ApiException.badRequest("Date is required");
        Map<String, Object> s = settings();
        int bays = ((Number) s.get("bays")).intValue();
        int slot = ((Number) s.get("slotMinutes")).intValue();
        int length = minutes == null ? slot : Check.integer(minutes, "Length", 15, 720);
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("date", date.toString());
        out.put("minutes", length);
        List<Map<String, Object>> slots = new ArrayList<>();
        out.put("slots", slots);

        String closedReason = sql.value("SELECT reason FROM closed_dates WHERE date = :d", String.class, "d", date);
        Map<String, Object> day = sql.one("""
                SELECT is_open, opens, closes FROM opening_hours WHERE weekday = :w""", "w", date.getDayOfWeek().getValue());
        LocalDate today = today();
        String why = null;
        if (forCustomer && !Boolean.TRUE.equals(s.get("enabled"))) why = "Online booking is not open at the moment. Please call the garage.";
        else if (date.isBefore(today)) why = "This day has passed.";
        else if (forCustomer && date.isAfter(today.plusDays(((Number) s.get("daysAhead")).intValue())))
            why = "Bookings open " + s.get("daysAhead") + " days ahead.";
        else if (closedReason != null) why = closedReason.isBlank() ? "The garage is closed on this day." : "Closed: " + closedReason;
        else if (day == null || !Boolean.TRUE.equals(day.get("is_open"))) why = "The garage is closed on this day.";
        if (why != null) {
            out.put("closed", why);
            return out;
        }
        LocalTime opens = toTime(day.get("opens")), closes = toTime(day.get("closes"));
        int open = opens.getHour() * 60 + opens.getMinute(), close = closes.getHour() * 60 + closes.getMinute();
        LocalDateTime earliest = LocalDateTime.now(zone()).plusHours(forCustomer ? ((Number) s.get("leadHours")).intValue() : 0);
        List<int[]> booked = bookedIntervals(date, null);
        for (int t = open; t + Math.min(length, slot) <= close; t += slot) {
            LocalTime time = LocalTime.of(t / 60, t % 60);
            if (LocalDateTime.of(date, time).isBefore(earliest)) continue;
            int free = bays - peakLoad(booked, t, Math.min(length, close - t));
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("start", String.format("%02d:%02d", t / 60, t % 60));
            m.put("free", Math.max(free, 0));
            m.put("available", free > 0);
            if (!forCustomer || free > 0) slots.add(m);
        }
        if (slots.isEmpty()) out.put("closed", "No free times left on this day.");
        return out;
    }

    /** Throws unless a customer may book this start time. Call inside the booking transaction. */
    void checkBookable(LocalDate date, LocalTime start, int minutes, UUID exceptAppointment) {
        // One booking at a time per day: stops two customers taking the last bay together.
        sql.value("SELECT pg_advisory_xact_lock(hashtext(:k))::text", String.class, "k", "booking:" + date);
        Map<String, Object> a = availability(date, minutes, true);
        if (a.get("closed") != null) throw ApiException.conflict((String) a.get("closed"));
        String hhmm = String.format("%02d:%02d", start.getHour(), start.getMinute());
        @SuppressWarnings("unchecked")
        List<Map<String, Object>> slots = (List<Map<String, Object>>) a.get("slots");
        boolean ok = slots.stream().anyMatch(x -> hhmm.equals(x.get("start")) && Boolean.TRUE.equals(x.get("available")));
        if (!ok) throw ApiException.conflict("That time is no longer free. Please choose another time.");
    }

    static LocalTime toTime(Object o) {
        if (o instanceof LocalTime t) return t;
        if (o instanceof java.sql.Time t) return t.toLocalTime();
        return LocalTime.parse(String.valueOf(o));
    }

    private static String orEmpty(String s) {
        return s == null ? "" : s;
    }
}
