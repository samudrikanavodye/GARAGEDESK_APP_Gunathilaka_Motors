package lk.gunathilakamotors.garagedesk.web;

import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.validation.Valid;
import lk.gunathilakamotors.garagedesk.dto.Requests;
import lk.gunathilakamotors.garagedesk.service.InvoiceService;

@RestController
@RequestMapping("/api/invoices")
@Tag(name = "Invoices")
public class InvoiceController {

    private final InvoiceService invoices;

    public InvoiceController(InvoiceService invoices) {
        this.invoices = invoices;
    }

    @GetMapping
    public List<Map<String, Object>> list(@RequestParam(required = false) String status) {
        return invoices.list(status);
    }

    @GetMapping("/{id}")
    public Map<String, Object> get(@PathVariable UUID id) {
        return invoices.get(id);
    }

    @PostMapping("/{id}/pay")
    @PreAuthorize("hasAnyRole('OWNER','ADVISOR')")
    public Map<String, Object> pay(@PathVariable UUID id, @Valid @RequestBody Requests.Payment b) {
        return invoices.pay(id, b.method());
    }

    @PostMapping("/{id}/void")
    @PreAuthorize("hasRole('OWNER')")
    public Map<String, Object> voidInvoice(@PathVariable UUID id,
            @org.springframework.security.core.annotation.AuthenticationPrincipal org.springframework.security.oauth2.jwt.Jwt jwt) {
        return invoices.voidInvoice(id, lk.gunathilakamotors.garagedesk.common.CurrentUser.from(jwt));
    }
}
