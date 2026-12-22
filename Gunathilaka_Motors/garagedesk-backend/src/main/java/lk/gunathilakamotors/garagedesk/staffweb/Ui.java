package lk.gunathilakamotors.garagedesk.staffweb;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.text.DecimalFormat;
import java.text.DecimalFormatSymbols;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

import org.springframework.stereotype.Component;

import lk.gunathilakamotors.garagedesk.config.AppProperties;

/** Formatting helpers for the staff web templates, used as ${@ui.money(x)}. */
@Component("ui")
public class Ui {

    private static final DateTimeFormatter NICE = DateTimeFormatter.ofPattern("EEE d MMM yyyy", Locale.ENGLISH);
    private static final DateTimeFormatter SHORT = DateTimeFormatter.ofPattern("EEE d MMM", Locale.ENGLISH);
    private static final DateTimeFormatter STAMP = DateTimeFormatter.ofPattern("d MMM yyyy, HH:mm", Locale.ENGLISH);

    private final ZoneId zone;

    public Ui(AppProperties props) {
        this.zone = ZoneId.of(props.timezone());
    }

    public static BigDecimal dec(Object o) {
        if (o == null) return BigDecimal.ZERO;
        if (o instanceof BigDecimal d) return d;
        return new BigDecimal(o.toString());
    }

    public String money(Object v) {
        DecimalFormat f = new DecimalFormat("#,##0.00", DecimalFormatSymbols.getInstance(Locale.ENGLISH));
        return "Rs " + f.format(dec(v));
    }

    public String qty(Object v) {
        return dec(v).stripTrailingZeros().toPlainString();
    }

    public String date(Object iso) {
        if (iso == null) return "";
        try {
            return LocalDate.parse(iso.toString().substring(0, 10)).format(NICE);
        } catch (RuntimeException e) {
            return iso.toString();
        }
    }

    public String shortDate(Object iso) {
        if (iso == null) return "";
        try {
            return LocalDate.parse(iso.toString().substring(0, 10)).format(SHORT);
        } catch (RuntimeException e) {
            return iso.toString();
        }
    }

    public String when(Object ts) {
        if (ts == null) return "";
        if (ts instanceof OffsetDateTime o) return o.atZoneSameInstant(zone).format(STAMP);
        if (ts instanceof java.sql.Timestamp t) return t.toInstant().atZone(zone).format(STAMP);
        return ts.toString();
    }

    public String today() {
        return LocalDate.now(zone).toString();
    }

    public String plusDays(int days) {
        return LocalDate.now(zone).plusDays(days).toString();
    }

    /** CSS class for a job, appointment or invoice status badge. */
    public String badge(Object status) {
        String s = status == null ? "" : status.toString();
        return switch (s) {
            case "Booked", "Requested" -> "badge badge-blue";
            case "In Progress", "Proposed" -> "badge badge-amber";
            case "Waiting Parts", "Unpaid" -> "badge badge-orange";
            case "Quality Check" -> "badge badge-purple";
            case "Ready", "Confirmed", "Paid" -> "badge badge-green";
            case "Delivered", "Arrived" -> "badge badge-gray";
            case "Declined", "Cancelled", "NoShow", "Void" -> "badge badge-red";
            default -> "badge badge-gray";
        };
    }

    public String statusLabel(Object status) {
        return "NoShow".equals(status) ? "No-show" : String.valueOf(status);
    }

    /** Parts + labour of a job card. */
    @SuppressWarnings("unchecked")
    public BigDecimal jobTotal(Map<String, Object> job) {
        BigDecimal t = BigDecimal.ZERO;
        for (Map<String, Object> p : (List<Map<String, Object>>) job.getOrDefault("parts", List.of()))
            t = t.add(dec(p.get("qty")).multiply(dec(p.get("price"))));
        for (Map<String, Object> l : (List<Map<String, Object>>) job.getOrDefault("labour", List.of()))
            t = t.add(dec(l.get("hours")).multiply(dec(l.get("rate"))));
        return t;
    }

    /** subtotal, discount, tax %, tax amount and total of an invoice (same rule as the invoice_totals view). */
    @SuppressWarnings("unchecked")
    public Map<String, BigDecimal> invoiceTotals(Map<String, Object> inv) {
        BigDecimal sub = BigDecimal.ZERO;
        for (Map<String, Object> i : (List<Map<String, Object>>) inv.getOrDefault("items", List.of()))
            sub = sub.add(dec(i.get("qty")).multiply(dec(i.get("price"))));
        BigDecimal disc = dec(inv.get("discount"));
        BigDecimal rate = dec(inv.get("tax"));
        BigDecimal taxable = sub.subtract(disc);
        BigDecimal tax = taxable.multiply(rate).divide(BigDecimal.valueOf(100), 2, RoundingMode.HALF_UP);
        Map<String, BigDecimal> out = new LinkedHashMap<>();
        out.put("subtotal", sub);
        out.put("discount", disc);
        out.put("rate", rate);
        out.put("tax", tax);
        out.put("total", taxable.add(tax));
        return out;
    }

    public BigDecimal lineTotal(Object a, Object b) {
        return dec(a).multiply(dec(b));
    }
}
