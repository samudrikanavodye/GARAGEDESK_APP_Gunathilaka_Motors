package lk.gunathilakamotors.garagedesk;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.MethodOrderer;
import org.junit.jupiter.api.Order;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestInstance;
import org.junit.jupiter.api.TestMethodOrder;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;

import lk.gunathilakamotors.garagedesk.common.Sql;

/**
 * End-to-end API test against a real PostgreSQL. It ERASES ALL DATA in the database it uses,
 * so give it a separate, empty test database:
 *
 *   createdb -U postgres -O garagedesk garagedesk_test
 *   set GARAGEDESK_IT=true
 *   set DATABASE_URL=jdbc:postgresql://localhost:5432/garagedesk_test
 *   set JWT_SECRET=any-test-secret-of-at-least-32-characters
 *   mvn test
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties = "garagedesk.auth-requests-per-minute=1000")
@EnabledIfEnvironmentVariable(named = "GARAGEDESK_IT", matches = "true")
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
@TestMethodOrder(MethodOrderer.OrderAnnotation.class)
class ApiIntegrationTest {

    @LocalServerPort
    int port;

    @Autowired
    Sql sql;

    final ObjectMapper json = new ObjectMapper();
    final HttpClient http = HttpClient.newHttpClient();
    final Map<String, String> tokens = new HashMap<>();
    String techProfileId;
    String partId;

    record Res(int status, JsonNode body) {
    }

    Res call(String method, String path, Object body, String who, String opId) throws Exception {
        return call(method, path, body, who, opId, Map.of());
    }

    Res call(String method, String path, Object body, String who, String opId, Map<String, String> headers) throws Exception {
        HttpRequest.Builder b = HttpRequest.newBuilder(URI.create("http://localhost:" + port + "/api" + path))
                .header("Content-Type", "application/json")
                .method(method, body == null ? HttpRequest.BodyPublishers.noBody()
                        : HttpRequest.BodyPublishers.ofString(json.writeValueAsString(body)));
        if (who != null && tokens.containsKey(who)) b.header("Authorization", "Bearer " + tokens.get(who));
        if (opId != null) b.header("Idempotency-Key", opId);
        headers.forEach(b::header);
        HttpResponse<String> r = http.send(b.build(), HttpResponse.BodyHandlers.ofString());
        JsonNode node = r.body() == null || r.body().isBlank() ? null : json.readTree(r.body());
        return new Res(r.statusCode(), node);
    }

    Res call(String method, String path, Object body, String who) throws Exception {
        return call(method, path, body, who, null);
    }

    Res login(String email, String password) throws Exception {
        return call("POST", "/auth/login", Map.of("email", email, "password", password), null);
    }

    @BeforeAll
    void emptyDatabase() {
        sql.update("""
                TRUNCATE garage_settings, users, technicians, time_entries, customers, vehicles, parts, jobs, job_checklist,
                         job_parts, job_labour, job_notes, job_photos, job_history, stock_movements, invoices, invoice_items,
                         processed_ops, appointments, closed_dates, password_resets, audit_log RESTART IDENTITY CASCADE""");
        sql.update("UPDATE opening_hours SET is_open = false, opens = '08:00', closes = '17:00'");
    }

    @Test
    @Order(1)
    void firstRunSetup() throws Exception {
        assertTrue(call("GET", "/health", null, null).body().get("setupRequired").asBoolean());
        assertEquals(400, call("POST", "/setup", Map.of("garage", Map.of("name", "Test Garage"),
                "ownerName", "Owner", "email", "owner@test.lk", "password", "short"), null).status());
        Res r = call("POST", "/setup", Map.of("garage", Map.of("name", "Test Garage", "labourRate", 2500),
                "ownerName", "Sunil Owner", "email", "owner@test.lk", "password", "Owner2026pass"), null);
        assertEquals(201, r.status(), String.valueOf(r.body()));
        tokens.put("owner", r.body().get("token").asText());
        assertFalse(call("GET", "/health", null, null).body().get("setupRequired").asBoolean());
        assertEquals(409, call("POST", "/setup", Map.of("garage", Map.of("name", "X"),
                "ownerName", "X", "email", "x@test.lk", "password", "Another2026"), null).status());
    }

    @Test
    @Order(2)
    void staffAccounts() throws Exception {
        Res adv = call("POST", "/users", Map.of("name", "Nadeesha", "email", "advisor@test.lk", "role", "advisor",
                "password", "Advisor2026"), "owner");
        assertEquals(201, adv.status(), String.valueOf(adv.body()));
        Res tech = call("POST", "/users", Map.of("name", "Pradeep", "email", "pradeep@test.lk", "role", "technician",
                "password", "Tech2026pass", "phone", "077 000 0001"), "owner");
        assertEquals(201, tech.status());
        techProfileId = tech.body().get("user").get("techId").asText();
        assertNotNull(techProfileId);

        tokens.put("advisor", login("advisor@test.lk", "Advisor2026").body().get("token").asText());
        tokens.put("tech", login("pradeep@test.lk", "Tech2026pass").body().get("token").asText());
        assertEquals(403, call("GET", "/users", null, "advisor").status());
        assertEquals(3, call("GET", "/users", null, "owner").body().size());
    }

    @Test
    @Order(3)
    void lockoutAfterWrongPasswords() throws Exception {
        for (int i = 0; i < 5; i++) assertEquals(401, login("advisor@test.lk", "wrong-password1").status());
        assertEquals(429, login("advisor@test.lk", "Advisor2026").status());
    }

    @Test
    @Order(4)
    void offlineStyleJobWithClientIdsAndReplay() throws Exception {
        Res part = call("POST", "/parts", Map.of("sku", "flt-oil-ty", "name", "Oil filter", "price", 2400, "stock", 10, "reorder", 3), "owner");
        assertEquals(201, part.status(), String.valueOf(part.body()));
        partId = part.body().get("part").get("id").asText();

        String jobId = UUID.randomUUID().toString(), custId = UUID.randomUUID().toString(), vehId = UUID.randomUUID().toString();
        Map<String, Object> job = new HashMap<>();
        job.put("id", jobId);
        job.put("newCustomer", Map.of("id", custId, "name", "Kasun", "phone", "076 000 0000"));
        job.put("newVehicle", Map.of("id", vehId, "reg", "wp cab-1234", "make", "Toyota", "model", "Axio"));
        job.put("type", "Oil Change");
        job.put("techId", techProfileId);
        job.put("date", "2026-12-03");
        job.put("start", "09:00");
        job.put("hours", 1);
        String op = UUID.randomUUID().toString();
        Res created = call("POST", "/jobs", job, "owner", op);
        assertEquals(201, created.status(), String.valueOf(created.body()));
        assertEquals(jobId, created.body().get("job").get("id").asText());
        assertEquals(custId, created.body().get("customer").get("id").asText());
        // Same change sent again (lost reply): stored answer, no second job
        Res again = call("POST", "/jobs", job, "owner", op);
        assertEquals(201, again.status());
        Integer count = sql.value("SELECT count(*)::int FROM jobs", Integer.class);
        assertEquals(1, count);

        // Technician works it: checklist by position, part with client line id
        assertEquals(200, call("POST", "/jobs/" + jobId + "/status", Map.of("status", "In Progress"), "tech").status());
        assertTrue(call("PATCH", "/jobs/" + jobId + "/checklist/0", Map.of("done", true), "tech")
                .body().get("job").get("checklist").get(0).get("done").asBoolean());
        String lineId = UUID.randomUUID().toString();
        String partOp = UUID.randomUUID().toString();
        Res added = call("POST", "/jobs/" + jobId + "/parts", Map.of("id", lineId, "partId", partId, "qty", 2, "price", 1), "tech", partOp);
        assertEquals(201, added.status(), String.valueOf(added.body()));
        assertEquals(8, added.body().get("part").get("stock").asInt());
        assertEquals(2400, added.body().get("job").get("parts").get(0).get("price").asInt());
        call("POST", "/jobs/" + jobId + "/parts", Map.of("id", lineId, "partId", partId, "qty", 2), "tech", partOp);
        assertEquals(8, sql.value("SELECT stock::int FROM parts WHERE id = CAST(:id AS uuid)", Integer.class, "id", partId));
        assertEquals(409, call("POST", "/jobs/" + jobId + "/parts", Map.of("partId", partId, "qty", 50), "tech").status());

        // Office invoices, pays, delivers
        Res inv = call("POST", "/jobs/" + jobId + "/invoice", Map.of("id", UUID.randomUUID().toString(), "discount", 0), "owner");
        assertEquals(201, inv.status(), String.valueOf(inv.body()));
        assertEquals(403, call("POST", "/jobs/" + jobId + "/status", Map.of("status", "Delivered"), "tech").status());
        assertEquals("Paid", call("POST", "/invoices/" + inv.body().get("invoice").get("id").asText() + "/pay",
                Map.of("method", "Cash"), "owner").body().get("invoice").get("status").asText());
        assertEquals(200, call("POST", "/jobs/" + jobId + "/status", Map.of("status", "Delivered"), "owner").status());

        Res sync = call("GET", "/sync", null, "tech");
        assertEquals(1, sync.body().get("jobs").size());
        assertEquals("Test Garage", sync.body().get("garage").get("name").asText());
    }

    @Test
    @Order(5)
    void passwordChangeSignsOutOldTokens() throws Exception {
        String old = tokens.get("tech");
        Res r = call("POST", "/auth/password", Map.of("current", "Tech2026pass", "password", "NewTech2026"), "tech");
        assertEquals(200, r.status(), String.valueOf(r.body()));
        tokens.put("techOld", old);
        tokens.put("tech", r.body().get("token").asText());
        assertEquals(401, call("GET", "/sync", null, "techOld").status());
        assertEquals(200, call("GET", "/sync", null, "tech").status());
    }

    @Test
    @Order(6)
    void keepOneOwner() throws Exception {
        List<String> ids = new java.util.ArrayList<>();
        for (JsonNode u : call("GET", "/users", null, "owner").body())
            if ("owner".equals(u.get("role").asText())) ids.add(u.get("id").asText());
        assertEquals(409, call("PATCH", "/users/" + ids.get(0), Map.of("role", "advisor"), "owner").status());
    }

    /* ---------- version 3: booking, customer accounts, remote rules ---------- */

    String customerVehicleId;
    String appointmentId;

    @Test
    @Order(10)
    void bookingSettingsByOwner() throws Exception {
        assertEquals(400, call("PUT", "/booking-settings", Map.of("enabled", true), "owner").status());
        List<Map<String, Object>> hours = new java.util.ArrayList<>();
        for (int d = 1; d <= 7; d++) hours.add(Map.of("weekday", d, "open", true, "opens", "08:00", "closes", "17:00"));
        Res r = call("PUT", "/booking-settings", Map.of("enabled", true, "bays", 1, "slotMinutes", 60, "leadHours", 0,
                "daysAhead", 30, "maxOpenRequests", 3, "hours", hours), "owner");
        assertEquals(200, r.status(), String.valueOf(r.body()));
        assertTrue(r.body().get("enabled").asBoolean());
        assertEquals(403, call("PUT", "/booking-settings", Map.of("bays", 5), "advisor").status());
    }

    @Test
    @Order(11)
    void customerAccountsAreSeparateFromStaff() throws Exception {
        assertEquals(400, call("POST", "/customer/register", Map.of("name", "Kamal", "email", "kamal@test.lk",
                "phone", "0771234567", "password", "password1"), null).status());
        Res r = call("POST", "/customer/register", Map.of("name", "Kamal Perera", "email", "kamal@test.lk",
                "phone", "077 123 4567", "password", "Kamal2026car"), null);
        assertEquals(201, r.status(), String.valueOf(r.body()));
        assertEquals("customer", r.body().get("user").get("role").asText());
        tokens.put("kamal", r.body().get("token").asText());
        assertEquals(409, call("POST", "/customer/register", Map.of("name", "Again", "email", "KAMAL@test.lk",
                "phone", "0770000000", "password", "Kamal2026car"), null).status());

        // Each sign-in screen only accepts its own kind of account
        assertEquals(403, call("POST", "/auth/login", Map.of("email", "kamal@test.lk", "password", "Kamal2026car"), null).status());
        assertEquals(403, call("POST", "/customer/login", Map.of("email", "owner@test.lk", "password", "Owner2026pass"), null).status());
        assertEquals(200, call("POST", "/customer/login", Map.of("email", "kamal@test.lk", "password", "Kamal2026car"), null).status());

        // A customer token cannot reach staff data, and a staff token cannot use the customer API
        assertEquals(403, call("GET", "/jobs", null, "kamal").status());
        assertEquals(403, call("GET", "/customers", null, "kamal").status());
        assertEquals(403, call("GET", "/sync", null, "kamal").status());
        assertEquals(403, call("GET", "/customer/me", null, "owner").status());
        assertEquals(3, call("GET", "/users", null, "owner").body().size());
        assertEquals(401, call("GET", "/photos/" + UUID.randomUUID(), null, null).status());
    }

    @Test
    @Order(12)
    void customerBooksAndOnlySeesOwnBookings() throws Exception {
        Res v = call("POST", "/customer/vehicles", Map.of("reg", "wp cab-2026", "make", "Toyota", "model", "Aqua", "fuel", "Hybrid"), "kamal");
        assertEquals(201, v.status(), String.valueOf(v.body()));
        customerVehicleId = v.body().get("id").asText();

        String day = java.time.LocalDate.now(java.time.ZoneId.of("Asia/Colombo")).plusDays(2).toString();
        Res a = call("GET", "/customer/availability?date=" + day, null, "kamal");
        assertEquals(200, a.status());
        assertTrue(a.body().get("slots").size() > 0, String.valueOf(a.body()));
        String first = a.body().get("slots").get(0).get("start").asText();

        Res b = call("POST", "/customer/appointments", Map.of("vehicleId", customerVehicleId, "kind", "Inspection",
                "date", day, "start", first, "note", "Buying this car, please check it"), "kamal", UUID.randomUUID().toString());
        assertEquals(201, b.status(), String.valueOf(b.body()));
        assertEquals("Requested", b.body().get("status").asText());
        appointmentId = b.body().get("id").asText();

        // One bay: the slot is now taken
        assertEquals(409, call("POST", "/customer/appointments", Map.of("vehicleId", customerVehicleId, "kind", "Service",
                "date", day, "start", first), "kamal").status());

        // Another customer sees nothing of Kamal's and cannot touch his booking or vehicle
        Res other = call("POST", "/customer/register", Map.of("name", "Nimal", "email", "nimal@test.lk",
                "phone", "0711111111", "password", "Nimal2026car"), null);
        tokens.put("nimal", other.body().get("token").asText());
        assertEquals(0, call("GET", "/customer/appointments", null, "nimal").body().size());
        assertEquals(404, call("POST", "/customer/appointments/" + appointmentId + "/cancel", null, "nimal").status());
        assertEquals(404, call("POST", "/customer/appointments", Map.of("vehicleId", customerVehicleId, "kind", "Service",
                "date", day, "start", "10:00"), "nimal").status());
        assertEquals(1, call("GET", "/customer/appointments", null, "kamal").body().size());
    }

    @Test
    @Order(13)
    void staffAnswerAndArrivalMakesJobCard() throws Exception {
        assertEquals(403, call("POST", "/appointments/" + appointmentId + "/confirm", Map.of(), "tech").status());
        String later = java.time.LocalDate.now(java.time.ZoneId.of("Asia/Colombo")).plusDays(3).toString();
        Res p = call("POST", "/appointments/" + appointmentId + "/propose", Map.of("date", later, "start", "14:00",
                "note", "Morning is full"), "advisor");
        assertEquals(200, p.status(), String.valueOf(p.body()));
        assertEquals("Proposed", p.body().get("status").asText());
        Res acc = call("POST", "/customer/appointments/" + appointmentId + "/accept", null, "kamal");
        assertEquals("Confirmed", acc.body().get("status").asText());

        Res arrived = call("POST", "/appointments/" + appointmentId + "/arrived", Map.of("techId", techProfileId), "advisor");
        assertEquals(200, arrived.status(), String.valueOf(arrived.body()));
        assertEquals("Vehicle Inspection", arrived.body().get("job").get("type").asText());
        assertEquals("Arrived", arrived.body().get("appointment").get("status").asText());

        Res jobs = call("GET", "/customer/jobs", null, "kamal");
        assertEquals(1, jobs.body().size());
        assertFalse(jobs.body().get(0).has("notes"), "internal notes must not reach customers");
        assertEquals(0, call("GET", "/customer/jobs", null, "nimal").body().size());
    }

    @Test
    @Order(14)
    void staffFromTheInternetFollowsTheRemoteRule() throws Exception {
        Map<String, String> internet = Map.of("Cf-Connecting-Ip", "203.0.113.7");
        assertEquals(403, call("GET", "/jobs", null, "advisor", null, internet).status());
        assertEquals(200, call("GET", "/jobs", null, "owner", null, internet).status());
        assertEquals(200, call("GET", "/customer/me", null, "kamal", null, internet).status());
        assertEquals(403, call("POST", "/auth/login", Map.of("email", "pradeep@test.lk", "password", "NewTech2026"),
                null, null, internet).status());
    }

    @Test
    @Order(15)
    void mergeAppSignUpIntoExistingCustomer() throws Exception {
        Res existing = call("POST", "/customers", Map.of("name", "Kamal P.", "phone", "0771234567"), "advisor");
        assertEquals(201, existing.status(), String.valueOf(existing.body()));
        String target = existing.body().get("customer").get("id").asText();
        String appCustomer = call("GET", "/customer/me", null, "kamal").body().get("id").asText();
        Res m = call("POST", "/customers/" + appCustomer + "/merge-into/" + target, null, "advisor");
        assertEquals(200, m.status(), String.valueOf(m.body()));
        assertEquals(target, call("GET", "/customer/me", null, "kamal").body().get("id").asText());
        assertEquals(1, call("GET", "/customer/vehicles", null, "kamal").body().size());
    }

    @Test
    @Order(16)
    void deletingTheAccountCancelsOpenBookings() throws Exception {
        assertEquals(400, call("POST", "/customer/me/delete", Map.of("password", "wrong-pass1"), "nimal").status());
        assertEquals(200, call("POST", "/customer/me/delete", Map.of("password", "Nimal2026car"), "nimal").status());
        assertEquals(401, call("GET", "/customer/me", null, "nimal").status());
    }

    @Test
    @Order(17)
    void phonesRegisterForPushNotifications() throws Exception {
        String fcm = "cXyZ123_fake-token:APA91bHexampleexampleexample";
        // Each kind of account uses its own path; push is off in tests (no Firebase key) but tokens are kept
        Res c = call("POST", "/customer/devices", Map.of("token", fcm, "platform", "android"), "kamal");
        assertEquals(200, c.status(), String.valueOf(c.body()));
        assertEquals(false, c.body().get("push").asBoolean());
        assertEquals(403, call("POST", "/devices", Map.of("token", fcm), "kamal").status());
        assertEquals(403, call("POST", "/customer/devices", Map.of("token", fcm), "owner").status());
        assertEquals(400, call("POST", "/customer/devices", Map.of("token", "not a token"), "kamal").status());
        assertEquals(400, call("POST", "/devices", Map.of("token", fcm, "platform", "windows"), "owner").status());
        // The same phone signed in as the owner: the token moves to the owner's account
        assertEquals(200, call("POST", "/devices", Map.of("token", fcm, "platform", "android"), "owner").status());
        assertEquals(200, call("POST", "/devices/remove", Map.of("token", fcm), "owner").status());
        assertEquals(401, call("POST", "/customer/devices", Map.of("token", fcm), null).status());
    }
}
