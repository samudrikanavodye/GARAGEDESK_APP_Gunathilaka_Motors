package lk.gunathilakamotors.garagedesk.web;

import java.time.OffsetDateTime;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.UUID;

import org.springframework.http.CacheControl;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.namedparam.MapSqlParameterSource;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import lk.gunathilakamotors.garagedesk.catalog.ServiceCatalog;
import lk.gunathilakamotors.garagedesk.common.CurrentUser;
import lk.gunathilakamotors.garagedesk.common.Sql;
import lk.gunathilakamotors.garagedesk.config.AppProperties;
import lk.gunathilakamotors.garagedesk.read.ReadModel;
import lk.gunathilakamotors.garagedesk.service.AccountService;
import lk.gunathilakamotors.garagedesk.service.JobService;
import lk.gunathilakamotors.garagedesk.service.PushService;

/** Health, the data a phone keeps for offline use, dashboard figures and photos. */
@RestController
@RequestMapping("/api")
@Tag(name = "Overview")
public class OverviewController {

    private final Sql sql;
    private final ReadModel read;
    private final JobService jobs;
    private final AccountService accounts;
    private final AppProperties props;
    private final PushService push;

    public OverviewController(Sql sql, ReadModel read, JobService jobs, AccountService accounts, AppProperties props,
            PushService push) {
        this.push = push;
        this.sql = sql;
        this.read = read;
        this.jobs = jobs;
        this.accounts = accounts;
        this.props = props;
    }

    @Operation(summary = "API and database status (no sign-in needed)")
    @GetMapping("/health")
    public Map<String, Object> health() {
        // From the internet only "up or not": no versions or set-up state for strangers.
        if (lk.gunathilakamotors.garagedesk.common.Client.isRemote()) {
            sql.value("SELECT 1", Integer.class);
            return Map.of("ok", true);
        }
        Map<String, Object> db = sql.one("SELECT now() AS time, split_part(version(), ' ', 2) AS version");
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("ok", true);
        out.put("time", db.get("time"));
        out.put("postgres", "PostgreSQL " + db.get("version"));
        out.put("backend", "Spring Boot");
        out.put("setupRequired", accounts.setupRequired());
        out.put("version", "3.1.0");
        out.put("push", push.enabled());
        return out;
    }

    @Operation(summary = "Everything a phone keeps for offline use: settings, people, vehicles, parts, "
            + "open jobs, and jobs and invoices from the last sync-days days")
    @GetMapping("/sync")
    public Map<String, Object> sync(@AuthenticationPrincipal Jwt jwt) {
        CurrentUser u = CurrentUser.from(jwt);
        Map<String, Object> me = new LinkedHashMap<>();
        me.put("id", u.id());
        me.put("name", u.name());
        me.put("role", u.role());
        me.put("techId", u.techId());
        MapSqlParameterSource days = new MapSqlParameterSource("days", props.syncDays());
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("garage", read.settings());
        out.put("techs", read.technicians());
        out.put("customers", read.customers());
        out.put("vehicles", read.vehicles());
        out.put("parts", read.parts());
        out.put("jobs", read.jobs("""
                (j.status <> 'Delivered' OR j.date >= current_date - CAST(:days AS integer)
                 OR j.updated_at >= now() - make_interval(days => CAST(:days AS integer)))""", days));
        out.put("invoices", read.invoices("""
                (status = 'Unpaid' OR date >= current_date - CAST(:days AS integer)
                 OR job_id IN (SELECT id FROM jobs WHERE status <> 'Delivered'))""", days));
        out.put("services", ServiceCatalog.CHECKLISTS);
        out.put("me", me);
        out.put("syncDays", props.syncDays());
        out.put("serverTime", OffsetDateTime.now());
        return out;
    }

    @Operation(summary = "Dashboard figures and weekly revenue for the last 12 weeks")
    @GetMapping("/dashboard")
    public Map<String, Object> dashboard() {
        Map<String, Object> d = new LinkedHashMap<>(sql.one("""
                SELECT
                  (SELECT count(*) FROM jobs WHERE status <> 'Delivered')::int AS open_jobs,
                  (SELECT count(*) FROM jobs WHERE status = 'Ready')::int AS ready_for_pickup,
                  (SELECT count(*) FROM jobs WHERE date = current_date)::int AS jobs_today,
                  (SELECT COALESCE(sum(total), 0) FROM invoice_totals WHERE status = 'Unpaid') AS unpaid_total,
                  (SELECT COALESCE(sum(total), 0) FROM invoice_totals
                    WHERE status = 'Paid' AND date_trunc('month', paid_at) = date_trunc('month', current_date)) AS collected_this_month,
                  (SELECT count(*) FROM parts WHERE active AND stock <= reorder)::int AS low_stock_parts"""));
        d.put("by_status", sql.list("SELECT status, count(*)::int AS count FROM jobs GROUP BY status ORDER BY status"));
        d.put("weekly_revenue", sql.list("""
                SELECT to_char(date_trunc('week', paid_at), 'YYYY-MM-DD') AS week, sum(total) AS total
                  FROM invoice_totals WHERE status = 'Paid' AND paid_at >= current_date - 84
                 GROUP BY 1 ORDER BY 1"""));
        return d;
    }

    @Operation(summary = "Job photo image (staff sign-in required)")
    @GetMapping("/photos/{id}")
    public ResponseEntity<byte[]> photo(@PathVariable UUID id) {
        Map<String, Object> p = jobs.photo(id);
        return ResponseEntity.ok()
                .contentType(MediaType.parseMediaType((String) p.get("mime")))
                .cacheControl(CacheControl.maxAge(java.time.Duration.ofDays(1)).cachePrivate())
                .body((byte[]) p.get("data"));
    }
}
