package lk.gunathilakamotors.garagedesk.service;

import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;

import lk.gunathilakamotors.garagedesk.common.Client;
import lk.gunathilakamotors.garagedesk.common.Sql;

/** Writes security-relevant events to audit_log (kept one year). Never throws: a failed audit write is only logged. */
@Service
public class AuditService {

    private static final Logger log = LoggerFactory.getLogger(AuditService.class);

    private final Sql sql;

    public AuditService(Sql sql) {
        this.sql = sql;
    }

    public void log(UUID userId, String actor, String action, String detail) {
        try {
            sql.update("INSERT INTO audit_log (user_id, actor, action, detail, ip) VALUES (CAST(:u AS uuid), :a, :ac, :d, :ip)",
                    "u", userId, "a", actor == null ? "" : actor, "ac", action,
                    "d", detail == null ? "" : (detail.length() > 500 ? detail.substring(0, 500) : detail),
                    "ip", Client.ip() + (Client.isRemote() ? " (internet)" : ""));
        } catch (RuntimeException e) {
            log.warn("Could not write audit event {}", action, e);
        }
    }

    public List<Map<String, Object>> recent(int limit) {
        return sql.list("""
                SELECT at, actor, action, detail, ip FROM audit_log ORDER BY at DESC LIMIT :n""", "n", Math.min(Math.max(limit, 1), 1000));
    }
}
