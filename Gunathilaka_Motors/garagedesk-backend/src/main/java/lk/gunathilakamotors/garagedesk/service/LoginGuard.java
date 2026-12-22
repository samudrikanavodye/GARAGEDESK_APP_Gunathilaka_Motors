package lk.gunathilakamotors.garagedesk.service;

import java.time.Instant;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Component;

import lk.gunathilakamotors.garagedesk.common.ApiException;
import lk.gunathilakamotors.garagedesk.config.AppProperties;

/**
 * Stops password guessing. After maxLoginFailures wrong passwords an email address is locked for
 * lockMinutes; after 20 wrong passwords from one network address (for any emails) that address is locked too.
 * Kept in memory: a restart clears it, which is acceptable for one garage server.
 */
@Component
public class LoginGuard {

    static final int IP_LIMIT = 20;

    private record Attempts(int failures, Instant lockedUntil) {
    }

    private final Map<String, Attempts> attempts = new ConcurrentHashMap<>();
    private final AppProperties props;

    public LoginGuard(AppProperties props) {
        this.props = props;
    }

    private static String emailKey(String email) {
        return "e:" + (email == null ? "" : email.trim().toLowerCase(Locale.ROOT));
    }

    private static String ipKey(String ip) {
        return "i:" + (ip == null ? "" : ip);
    }

    public void checkNotLocked(String email, String ip) {
        check(emailKey(email));
        check(ipKey(ip));
    }

    private void check(String key) {
        Attempts a = attempts.get(key);
        if (a != null && a.lockedUntil() != null && a.lockedUntil().isAfter(Instant.now())) {
            long minutes = Math.max(1, (a.lockedUntil().getEpochSecond() - Instant.now().getEpochSecond() + 59) / 60);
            throw new ApiException(HttpStatus.TOO_MANY_REQUESTS,
                    "Too many wrong passwords. Try again in " + minutes + " minute" + (minutes == 1 ? "" : "s") + ".");
        }
    }

    /** Records a wrong password. Returns true when this failure locked the email address. */
    public boolean failed(String email, String ip) {
        boolean locked = count(emailKey(email), props.maxLoginFailures());
        count(ipKey(ip), IP_LIMIT);
        return locked;
    }

    private boolean count(String key, int limit) {
        Attempts a = attempts.compute(key, (k, old) -> {
            boolean expired = old == null || (old.lockedUntil() != null && old.lockedUntil().isBefore(Instant.now()));
            int n = expired ? 1 : old.failures() + 1;
            Instant until = n >= limit ? Instant.now().plusSeconds(props.lockMinutes() * 60L) : null;
            return new Attempts(until != null ? 0 : n, until);
        });
        return a.lockedUntil() != null;
    }

    public void succeeded(String email) {
        attempts.remove(emailKey(email));
    }
}
