package lk.gunathilakamotors.garagedesk.service;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

import lk.gunathilakamotors.garagedesk.common.Sql;

/** Nightly clean-up. */
@Component
public class Housekeeping {

    private static final Logger log = LoggerFactory.getLogger(Housekeeping.class);

    private final Sql sql;

    public Housekeeping(Sql sql) {
        this.sql = sql;
    }

    /** Replay records are only needed while a phone may still resend a change: keep 60 days. */
    @Scheduled(cron = "0 30 3 * * *")
    public void removeOldReplayRecords() {
        int n = sql.update("DELETE FROM processed_ops WHERE created_at < now() - interval '60 days'");
        if (n > 0) log.info("Removed {} old change records", n);
        // Used or expired reset codes are useless after a day; the security log is kept one year.
        sql.update("DELETE FROM password_resets WHERE expires_at < now() - interval '1 day'");
        int a = sql.update("DELETE FROM audit_log WHERE at < now() - interval '365 days'");
        if (a > 0) log.info("Removed {} security log entries older than a year", a);
        // The app re-registers on every start; a phone silent for 90 days is gone or the app unused.
        sql.update("DELETE FROM device_tokens WHERE last_seen_at < now() - interval '90 days'");
    }
}
