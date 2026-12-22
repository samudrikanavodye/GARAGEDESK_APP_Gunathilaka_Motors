package lk.gunathilakamotors.garagedesk.service;

import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.regex.Pattern;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

import com.google.auth.oauth2.GoogleCredentials;
import com.google.firebase.FirebaseApp;
import com.google.firebase.FirebaseOptions;
import com.google.firebase.messaging.AndroidConfig;
import com.google.firebase.messaging.AndroidNotification;
import com.google.firebase.messaging.ApnsConfig;
import com.google.firebase.messaging.Aps;
import com.google.firebase.messaging.BatchResponse;
import com.google.firebase.messaging.FirebaseMessaging;
import com.google.firebase.messaging.FirebaseMessagingException;
import com.google.firebase.messaging.MessagingErrorCode;
import com.google.firebase.messaging.MulticastMessage;
import com.google.firebase.messaging.Notification;
import com.google.firebase.messaging.SendResponse;

import jakarta.annotation.PostConstruct;
import jakarta.annotation.PreDestroy;
import lk.gunathilakamotors.garagedesk.common.ApiException;
import lk.gunathilakamotors.garagedesk.common.Sql;
import lk.gunathilakamotors.garagedesk.config.AppProperties;

/**
 * Push notifications to the mobile app through Firebase Cloud Messaging (FCM).
 *
 * How it fits together:
 *  1. After sign-in the app asks Firebase for this phone's token and sends it to POST /api/(customer/)devices.
 *  2. When something happens (booking confirmed, car ready, new booking request) a service calls
 *     toCustomer(...) or toOffice(...).
 *  3. The message is sent only after the database change is committed, on a background thread, so a slow or
 *     unreachable Firebase never slows down or breaks the request.
 *  4. Firebase delivers it to the phones. Tokens Firebase reports as gone are deleted.
 *
 * Push is optional: without garagedesk.firebase-credentials everything else works and nothing is sent.
 */
@Service
public class PushService {

    private static final Logger log = LoggerFactory.getLogger(PushService.class);
    private static final String APP_NAME = "garagedesk";
    private static final Pattern TOKEN = Pattern.compile("^[A-Za-z0-9_:.\\-]{20,4096}$");
    private static final int MAX_DEVICES_PER_USER = 10;
    private static final int FCM_BATCH = 500;

    private final Sql sql;
    private final AppProperties props;
    private final ExecutorService worker = Executors.newSingleThreadExecutor(r -> {
        Thread t = new Thread(r, "push-sender");
        t.setDaemon(true);
        return t;
    });

    /** null while push is off. */
    private volatile FirebaseMessaging messaging;

    public PushService(Sql sql, AppProperties props) {
        this.sql = sql;
        this.props = props;
    }

    @PostConstruct
    void start() {
        String file = props.firebaseCredentials();
        if (file.isBlank()) {
            log.info("Push notifications are off (garagedesk.firebase-credentials is not set)");
            return;
        }
        try (InputStream in = Files.newInputStream(Path.of(file))) {
            FirebaseOptions options = FirebaseOptions.builder().setCredentials(GoogleCredentials.fromStream(in)).build();
            FirebaseApp app = FirebaseApp.getApps().stream()
                    .filter(a -> APP_NAME.equals(a.getName())).findFirst()
                    .orElseGet(() -> FirebaseApp.initializeApp(options, APP_NAME));
            messaging = FirebaseMessaging.getInstance(app);
            log.info("Push notifications are on");
        } catch (IOException | RuntimeException e) {
            // A wrong path or a broken key must not stop the server: log it clearly and carry on without push.
            log.error("Push notifications are off: could not use the Firebase key file '{}'", file, e);
        }
    }

    @PreDestroy
    void stop() {
        worker.shutdown();
    }

    public boolean enabled() {
        return messaging != null;
    }

    /* ---------- phones ---------- */

    /** Saves (or moves) a phone's token for this account. Called after every sign-in and app start. */
    public void register(UUID userId, String token, String platform) {
        String t = token == null ? "" : token.trim();
        if (!TOKEN.matcher(t).matches()) throw ApiException.badRequest("This is not a valid notification token");
        String p = platform == null || platform.isBlank() ? "android" : platform.trim().toLowerCase(java.util.Locale.ROOT);
        if (!p.equals("android") && !p.equals("ios")) throw ApiException.badRequest("platform must be android or ios");
        // A phone has one token. If someone else signed in on it before, the token now belongs to this account.
        sql.update("""
                INSERT INTO device_tokens (token, user_id, token_version, platform)
                SELECT :t, id, token_version, :p FROM users WHERE id = :u AND active
                ON CONFLICT (token) DO UPDATE
                   SET user_id = EXCLUDED.user_id, token_version = EXCLUDED.token_version,
                       platform = EXCLUDED.platform, last_seen_at = now()""",
                "t", t, "p", p, "u", userId);
        // Keep the newest few phones per account.
        sql.update("""
                DELETE FROM device_tokens WHERE user_id = :u AND token NOT IN
                  (SELECT token FROM device_tokens WHERE user_id = :u ORDER BY last_seen_at DESC LIMIT :n)""",
                "u", userId, "n", MAX_DEVICES_PER_USER);
    }

    /** Signing out: this phone stops getting this account's notifications. */
    public void unregister(UUID userId, String token) {
        sql.update("DELETE FROM device_tokens WHERE token = :t AND user_id = :u", "t", token == null ? "" : token.trim(), "u", userId);
    }

    /* ---------- sending ---------- */

    /** To the app account of a customer (if they have one). */
    public void toCustomer(UUID customerId, String title, String body, String type, Object id) {
        if (customerId == null) return;
        afterCommit(() -> send(tokens("u.customer_id = :c", "c", customerId), title, body, data(type, id)));
    }

    /** To the owner and service advisors (in practice the owner's phone). */
    public void toOffice(String title, String body, String type, Object id) {
        afterCommit(() -> send(tokens("u.role IN ('owner', 'advisor')"), title, body, data(type, id)));
    }

    private static Map<String, String> data(String type, Object id) {
        Map<String, String> d = new LinkedHashMap<>();
        d.put("type", type);
        if (id != null) d.put("id", id.toString());
        return d;
    }

    /** Runs the send after the current transaction commits (never for a change that was rolled back). */
    private void afterCommit(Runnable send) {
        if (messaging == null) return;
        Runnable task = () -> worker.execute(() -> {
            try {
                send.run();
            } catch (RuntimeException e) {
                log.warn("Push notification failed", e);
            }
        });
        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                @Override
                public void afterCommit() {
                    task.run();
                }
            });
        } else {
            task.run();
        }
    }

    /** Phones of active accounts that registered with the account's current password (token_version). */
    private List<String> tokens(String where, Object... kv) {
        return sql.list("""
                SELECT d.token FROM device_tokens d JOIN users u ON u.id = d.user_id
                 WHERE u.active AND d.token_version = u.token_version AND\s""" + where, kv)
                .stream().map(r -> (String) r.get("token")).toList();
    }

    private void send(List<String> tokens, String title, String body, Map<String, String> data) {
        FirebaseMessaging fcm = messaging;
        if (fcm == null || tokens.isEmpty()) return;
        List<String> gone = new ArrayList<>();
        for (int from = 0; from < tokens.size(); from += FCM_BATCH) {
            List<String> batch = tokens.subList(from, Math.min(from + FCM_BATCH, tokens.size()));
            MulticastMessage message = MulticastMessage.builder()
                    .addAllTokens(batch)
                    .setNotification(Notification.builder().setTitle(title).setBody(body).build())
                    .putAllData(data)
                    // Same booking or job: a newer notification replaces the older one on Android.
                    .setAndroidConfig(AndroidConfig.builder()
                            .setPriority(AndroidConfig.Priority.HIGH)
                            .setNotification(AndroidNotification.builder()
                                    .setTag(data.get("type") + ":" + data.getOrDefault("id", ""))
                                    .build())
                            .build())
                    .setApnsConfig(ApnsConfig.builder().setAps(Aps.builder().setSound("default").build()).build())
                    .build();
            try {
                BatchResponse result = fcm.sendEachForMulticast(message);
                List<SendResponse> responses = result.getResponses();
                for (int i = 0; i < responses.size(); i++) {
                    SendResponse r = responses.get(i);
                    if (r.isSuccessful() || r.getException() == null) continue;
                    MessagingErrorCode code = r.getException().getMessagingErrorCode();
                    // The app was uninstalled or the token belongs to another Firebase project: forget it.
                    if (code == MessagingErrorCode.UNREGISTERED || code == MessagingErrorCode.SENDER_ID_MISMATCH) {
                        gone.add(batch.get(i));
                    } else {
                        log.warn("Push to one phone failed: {}", code);
                    }
                }
            } catch (FirebaseMessagingException e) {
                log.warn("Push notification '{}' could not be sent: {}", title, e.getMessagingErrorCode());
            }
        }
        if (!gone.isEmpty()) {
            sql.update("DELETE FROM device_tokens WHERE token IN (:t)", "t", gone);
            log.info("Removed {} phones that no longer accept notifications", gone.size());
        }
    }
}
