package lk.gunathilakamotors.garagedesk.service;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import java.util.HexFormat;
import java.util.Map;
import java.util.UUID;

import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import lk.gunathilakamotors.garagedesk.common.ApiException;
import lk.gunathilakamotors.garagedesk.common.Sql;

/**
 * "Forgot password" for customer accounts: a 6-digit code is emailed, valid 20 minutes, 5 tries.
 * The answer never says whether an email address has an account.
 */
@Service
public class PasswordResetService {

    private static final SecureRandom RANDOM = new SecureRandom();
    private static final int MAX_TRIES = 5;

    private final Sql sql;
    private final PasswordEncoder passwords;
    private final MailService mail;
    private final AuthService auth;
    private final AuditService audit;

    public PasswordResetService(Sql sql, PasswordEncoder passwords, MailService mail, AuthService auth, AuditService audit) {
        this.sql = sql;
        this.passwords = passwords;
        this.mail = mail;
        this.auth = auth;
        this.audit = audit;
    }

    public static final String SENT = "If an account uses this email, a 6-digit code is on its way. It is valid for 20 minutes.";

    @Transactional
    public Map<String, Object> request(String email) {
        if (!mail.enabled())
            throw ApiException.badRequest("Password reset by email is not available. Please call the garage to reset your password.");
        Map<String, Object> u = sql.one("""
                SELECT id, name, email FROM users WHERE lower(email) = lower(:e) AND active AND role = 'customer'""",
                "e", email == null ? "" : email.trim());
        if (u != null) {
            UUID userId = (UUID) u.get("id");
            // At most 3 codes an hour per account
            Integer recent = sql.value("""
                    SELECT count(*)::int FROM password_resets WHERE user_id = :u AND created_at > now() - interval '1 hour'""",
                    Integer.class, "u", userId);
            if (recent == null || recent < 3) {
                String code = String.format("%06d", RANDOM.nextInt(1_000_000));
                sql.update("UPDATE password_resets SET used = true WHERE user_id = :u AND NOT used", "u", userId);
                sql.update("""
                        INSERT INTO password_resets (user_id, code_hash, expires_at)
                        VALUES (:u, :h, now() + interval '20 minutes')""", "u", userId, "h", hash(userId, code));
                mail.send((String) u.get("email"), "Your password reset code",
                        "Hello " + u.get("name") + ",\n\nYour code to reset your password is " + code
                                + ".\nIt is valid for 20 minutes. If you did not ask for this, ignore this email.\n");
            }
        }
        return Map.of("ok", true, "message", SENT);
    }

    /** A wrong code is counted even though the request fails, so the count is kept (no rollback). */
    @Transactional(noRollbackFor = ApiException.class)
    public Map<String, Object> reset(String email, String code, String newPassword) {
        AuthService.checkPassword(newPassword);
        Map<String, Object> u = sql.one("""
                SELECT id FROM users WHERE lower(email) = lower(:e) AND active AND role = 'customer'""",
                "e", email == null ? "" : email.trim());
        String wrong = "The code is wrong or has expired. Ask for a new code.";
        if (u == null) throw ApiException.badRequest(wrong);
        UUID userId = (UUID) u.get("id");
        Map<String, Object> r = sql.one("""
                SELECT id, code_hash, attempts FROM password_resets
                 WHERE user_id = :u AND NOT used AND expires_at > now() ORDER BY created_at DESC LIMIT 1 FOR UPDATE""",
                "u", userId);
        if (r == null) throw ApiException.badRequest(wrong);
        String given = code == null ? "" : code.trim();
        if (!MessageDigest.isEqual(hash(userId, given).getBytes(StandardCharsets.UTF_8),
                ((String) r.get("code_hash")).getBytes(StandardCharsets.UTF_8))) {
            int tries = ((Number) r.get("attempts")).intValue() + 1;
            sql.update("UPDATE password_resets SET attempts = :a, used = :used WHERE id = :id",
                    "a", tries, "used", tries >= MAX_TRIES, "id", r.get("id"));
            throw ApiException.badRequest(wrong);
        }
        sql.update("UPDATE password_resets SET used = true WHERE user_id = :u", "u", userId);
        sql.update("UPDATE users SET password_hash = :h, token_version = token_version + 1 WHERE id = :id",
                "h", passwords.encode(newPassword), "id", userId);
        audit.log(userId, email, "customer.password-reset", "by email code");
        return auth.issue(userId);
    }

    private static String hash(UUID userId, String code) {
        try {
            byte[] d = MessageDigest.getInstance("SHA-256").digest((userId + ":" + code).getBytes(StandardCharsets.UTF_8));
            return HexFormat.of().formatHex(d);
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
    }
}
