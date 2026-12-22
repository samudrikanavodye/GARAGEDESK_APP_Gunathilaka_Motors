package lk.gunathilakamotors.garagedesk.web;

import java.util.Map;

import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.validation.Valid;
import lk.gunathilakamotors.garagedesk.common.Check;
import lk.gunathilakamotors.garagedesk.common.Sql;
import lk.gunathilakamotors.garagedesk.dto.Requests;
import lk.gunathilakamotors.garagedesk.read.ReadModel;

@RestController
@RequestMapping("/api/settings")
@Tag(name = "Settings")
public class SettingsController {

    private final Sql sql;
    private final ReadModel read;

    public SettingsController(Sql sql, ReadModel read) {
        this.sql = sql;
        this.read = read;
    }

    @GetMapping
    public Map<String, Object> get() {
        return read.settings();
    }

    @PatchMapping
    @PreAuthorize("hasRole('OWNER')")
    @Transactional
    public Map<String, Object> update(@Valid @RequestBody Requests.Settings b) {
        Map<String, Object> c = Sql.cols();
        put(c, "name", Check.text(b.name(), "Name"));
        put(c, "tagline", Check.text(b.tagline(), "Tagline"));
        put(c, "address", Check.text(b.address(), "Address"));
        put(c, "phone", Check.text(b.phone(), "Phone"));
        put(c, "email", Check.text(b.email(), "Email"));
        put(c, "reg", Check.text(b.reg(), "Business reg."));
        put(c, "tax_rate", b.taxRate());
        put(c, "labour_rate", b.labourRate());
        if (!c.isEmpty()) {
            StringBuilder set = new StringBuilder();
            Object[] kv = new Object[c.size() * 2];
            int i = 0;
            for (var e : c.entrySet()) {
                if (set.length() > 0) set.append(", ");
                set.append(e.getKey()).append(" = :").append(e.getKey());
                kv[i++] = e.getKey();
                kv[i++] = e.getValue();
            }
            sql.update("UPDATE garage_settings SET " + set + ", updated_at = now() WHERE id = 1", kv);
        }
        return Map.of("garage", read.settings());
    }

    private static void put(Map<String, Object> m, String k, Object v) {
        if (v != null) m.put(k, v);
    }
}
