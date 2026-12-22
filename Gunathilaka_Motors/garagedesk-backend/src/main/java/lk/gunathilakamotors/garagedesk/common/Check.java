package lk.gunathilakamotors.garagedesk.common;

import java.math.BigDecimal;
import java.time.LocalTime;
import java.util.List;
import java.util.UUID;
import java.util.regex.Pattern;

/** Small validation helpers that throw 400 errors with readable messages. */
public final class Check {

    private static final Pattern TIME = Pattern.compile("^\\d{2}:\\d{2}$");

    private Check() {
    }

    public static String text(String v, String name, boolean required, int max) {
        if (v == null) {
            if (required) throw ApiException.badRequest(name + " is required");
            return null;
        }
        String s = v.trim();
        if (required && s.isEmpty()) throw ApiException.badRequest(name + " is required");
        if (s.length() > max) throw ApiException.badRequest(name + " is too long");
        return s;
    }

    public static String text(String v, String name) {
        return text(v, name, false, 500);
    }

    public static String required(String v, String name) {
        return text(v, name, true, 500);
    }

    public static BigDecimal number(BigDecimal v, String name, boolean required, double min, double max) {
        if (v == null) {
            if (required) throw ApiException.badRequest(name + " is required");
            return null;
        }
        if (v.doubleValue() < min || v.doubleValue() > max)
            throw ApiException.badRequest(name + " must be between " + fmt(min) + " and " + fmt(max));
        return v;
    }

    public static Integer integer(Integer v, String name, int min, int max) {
        if (v == null) return null;
        if (v < min || v > max) throw ApiException.badRequest(name + " must be between " + min + " and " + max);
        return v;
    }

    public static String oneOf(String v, String name, List<String> allowed, boolean required) {
        if (v == null || v.isBlank()) {
            if (required) throw ApiException.badRequest(name + " is required");
            return null;
        }
        if (!allowed.contains(v)) throw ApiException.badRequest(name + " must be one of: " + String.join(", ", allowed));
        return v;
    }

    public static LocalTime time(String v, String name) {
        if (v == null) return null;
        if (!TIME.matcher(v).matches()) throw ApiException.badRequest(name + " must be HH:MM");
        try {
            return LocalTime.parse(v);
        } catch (Exception e) {
            throw ApiException.badRequest(name + " must be HH:MM");
        }
    }

    public static UUID uuid(Object v, String name) {
        if (v == null || v.toString().isBlank()) return null;
        if (v instanceof UUID u) return u;
        try {
            return UUID.fromString(v.toString());
        } catch (IllegalArgumentException e) {
            throw ApiException.badRequest(name + " is not a valid id");
        }
    }

    private static String fmt(double d) {
        return d == Math.rint(d) ? String.valueOf((long) d) : String.valueOf(d);
    }
}
