package lk.gunathilakamotors.garagedesk.web;

import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.validation.Valid;
import lk.gunathilakamotors.garagedesk.common.CurrentUser;
import lk.gunathilakamotors.garagedesk.dto.Requests;
import lk.gunathilakamotors.garagedesk.read.ReadModel;
import lk.gunathilakamotors.garagedesk.service.StockService;

@RestController
@RequestMapping("/api/parts")
@Tag(name = "Parts & stock")
public class PartController {

    private static final String STAFF = "hasAnyRole('OWNER','ADVISOR')";

    private final StockService stock;
    private final ReadModel read;

    public PartController(StockService stock, ReadModel read) {
        this.stock = stock;
        this.read = read;
    }

    @GetMapping
    public List<Map<String, Object>> list(@RequestParam(defaultValue = "false") boolean low) {
        return low ? stock.lowStock() : read.parts();
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    @PreAuthorize(STAFF)
    public Map<String, Object> create(@RequestBody Requests.Part b, @AuthenticationPrincipal Jwt jwt) {
        return Map.of("part", stock.create(b, CurrentUser.from(jwt)));
    }

    @PatchMapping("/{id}")
    @PreAuthorize(STAFF)
    public Map<String, Object> update(@PathVariable UUID id, @RequestBody Requests.Part b) {
        return Map.of("part", stock.update(id, b));
    }

    @PostMapping("/{id}/adjust")
    @PreAuthorize(STAFF)
    public Map<String, Object> adjust(@PathVariable UUID id, @Valid @RequestBody Requests.StockAdjust b, @AuthenticationPrincipal Jwt jwt) {
        return Map.of("part", stock.adjust(id, b, CurrentUser.from(jwt)));
    }

    @GetMapping("/{id}/movements")
    public List<Map<String, Object>> movements(@PathVariable UUID id) {
        return stock.movements(id);
    }

    @DeleteMapping("/{id}")
    @PreAuthorize("hasRole('OWNER')")
    public Map<String, Object> delete(@PathVariable UUID id) {
        stock.deactivate(id);
        return Map.of("deleted", id);
    }
}
