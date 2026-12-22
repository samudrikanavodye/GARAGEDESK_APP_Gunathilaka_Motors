package lk.gunathilakamotors.garagedesk.web;

import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.HttpStatus;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.validation.Valid;
import lk.gunathilakamotors.garagedesk.common.CurrentUser;
import lk.gunathilakamotors.garagedesk.dto.Requests;
import lk.gunathilakamotors.garagedesk.service.InvoiceService;
import lk.gunathilakamotors.garagedesk.service.JobService;

/**
 * Job cards. Mutations return {"job": ...} (plus "part" / "vehicle" / "invoice"
 * when those changed) so the app can update its copy without reloading.
 */
@RestController
@RequestMapping("/api/jobs")
@Tag(name = "Job cards")
public class JobController {

    private static final String STAFF = "hasAnyRole('OWNER','ADVISOR')";

    private final JobService jobs;
    private final InvoiceService invoices;

    public JobController(JobService jobs, InvoiceService invoices) {
        this.jobs = jobs;
        this.invoices = invoices;
    }

    @Operation(summary = "Search job cards. status=open for everything not delivered")
    @GetMapping
    public List<Map<String, Object>> search(
            @RequestParam(required = false) String status,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
            @RequestParam(required = false) UUID techId,
            @RequestParam(required = false) String q) {
        return jobs.search(status, date, from, to, techId, q);
    }

    @GetMapping("/{id}")
    public Map<String, Object> get(@PathVariable UUID id) {
        return jobs.get(id);
    }

    @Operation(summary = "Book a job. Send customerId/vehicleId, or newCustomer/newVehicle to create them in the same step")
    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    @PreAuthorize(STAFF)
    public Map<String, Object> create(@Valid @RequestBody Requests.JobCreate b, @AuthenticationPrincipal Jwt jwt) {
        return jobs.create(b, CurrentUser.from(jwt));
    }

    @Operation(summary = "Edit a job: type, techId (null = unassigned), date, start, hours, odoIn, complaint, vehicleId")
    @PatchMapping("/{id}")
    @PreAuthorize(STAFF)
    public Map<String, Object> update(@PathVariable UUID id, @RequestBody Map<String, Object> b) {
        return jobs.update(id, b);
    }

    @Operation(summary = "Delete a job card; its parts go back into stock (owner only)")
    @DeleteMapping("/{id}")
    @PreAuthorize("hasRole('OWNER')")
    public Map<String, Object> delete(@PathVariable UUID id, @AuthenticationPrincipal Jwt jwt) {
        return jobs.delete(id, CurrentUser.from(jwt));
    }

    @Operation(summary = "Move a job to another status (technicians cannot deliver)")
    @PostMapping("/{id}/status")
    public Map<String, Object> status(@PathVariable UUID id, @Valid @RequestBody Requests.StatusChange b, @AuthenticationPrincipal Jwt jwt) {
        return jobs.changeStatus(id, b.status(), CurrentUser.from(jwt));
    }

    @Operation(summary = "Tick or untick a checklist item, given its position (0, 1, 2 ...) or its id")
    @PatchMapping("/{id}/checklist/{item}")
    public Map<String, Object> checklist(@PathVariable UUID id, @PathVariable String item, @RequestBody Requests.ChecklistToggle b) {
        return jobs.toggleChecklist(id, item, b.done());
    }

    @Operation(summary = "Add a part; deducts stock (409 if not enough)")
    @PostMapping("/{id}/parts")
    @ResponseStatus(HttpStatus.CREATED)
    public Map<String, Object> addPart(@PathVariable UUID id, @Valid @RequestBody Requests.PartLine b, @AuthenticationPrincipal Jwt jwt) {
        return jobs.addPart(id, b, CurrentUser.from(jwt));
    }

    @DeleteMapping("/{id}/parts/{lineId}")
    public Map<String, Object> removePart(@PathVariable UUID id, @PathVariable UUID lineId, @AuthenticationPrincipal Jwt jwt) {
        return jobs.removePart(id, lineId, CurrentUser.from(jwt));
    }

    @PostMapping("/{id}/labour")
    @ResponseStatus(HttpStatus.CREATED)
    public Map<String, Object> addLabour(@PathVariable UUID id, @Valid @RequestBody Requests.LabourLine b, @AuthenticationPrincipal Jwt jwt) {
        return jobs.addLabour(id, b, CurrentUser.from(jwt));
    }

    @DeleteMapping("/{id}/labour/{lineId}")
    public Map<String, Object> removeLabour(@PathVariable UUID id, @PathVariable UUID lineId) {
        return jobs.removeLabour(id, lineId);
    }

    @PostMapping("/{id}/notes")
    @ResponseStatus(HttpStatus.CREATED)
    public Map<String, Object> addNote(@PathVariable UUID id, @Valid @RequestBody Requests.Note b, @AuthenticationPrincipal Jwt jwt) {
        return jobs.addNote(id, b.id(), b.text(), CurrentUser.from(jwt));
    }

    @Operation(summary = "Upload a photo as {\"dataUrl\": \"data:image/jpeg;base64,...\"} (max 5 MB)")
    @PostMapping("/{id}/photos")
    @ResponseStatus(HttpStatus.CREATED)
    public Map<String, Object> addPhoto(@PathVariable UUID id, @RequestBody Requests.Image b) {
        return jobs.addPhoto(id, b.id(), b.dataUrl());
    }

    @DeleteMapping("/{id}/photos/{photoId}")
    public Map<String, Object> removePhoto(@PathVariable UUID id, @PathVariable UUID photoId) {
        return jobs.removePhoto(id, photoId);
    }

    @Operation(summary = "Save the customer's signature (data URL), or null to clear it")
    @PutMapping("/{id}/signature")
    public Map<String, Object> signature(@PathVariable UUID id, @RequestBody Requests.Image b, @AuthenticationPrincipal Jwt jwt) {
        return jobs.setSignature(id, b.dataUrl(), CurrentUser.from(jwt));
    }

    @Operation(summary = "Create the invoice from the job's parts and labour; locks those lines")
    @PostMapping("/{id}/invoice")
    @ResponseStatus(HttpStatus.CREATED)
    @PreAuthorize(STAFF)
    public Map<String, Object> invoice(@PathVariable UUID id, @Valid @RequestBody(required = false) Requests.InvoiceCreate b) {
        return invoices.createForJob(id, b == null ? null : b.id(), b == null ? null : b.discount());
    }
}
