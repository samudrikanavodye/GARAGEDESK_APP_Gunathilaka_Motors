package lk.gunathilakamotors.garagedesk.staffweb;

import java.io.IOException;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.CacheControl;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.multipart.MultipartFile;
import org.springframework.web.servlet.mvc.support.RedirectAttributes;

import lk.gunathilakamotors.garagedesk.catalog.ServiceCatalog;
import lk.gunathilakamotors.garagedesk.common.ApiException;
import lk.gunathilakamotors.garagedesk.dto.Requests;
import lk.gunathilakamotors.garagedesk.read.ReadModel;
import lk.gunathilakamotors.garagedesk.service.BookingService;
import lk.gunathilakamotors.garagedesk.service.InvoiceService;
import lk.gunathilakamotors.garagedesk.service.JobService;

/** Job cards: list, workshop board, job card page with checklist, parts, labour, notes, photos and invoice. */
@Controller
public class StaffJobsController {

    private static final String OFFICE = "hasAnyRole('OWNER','ADVISOR')";
    private static final Set<String> IMAGE_TYPES = Set.of("image/jpeg", "image/png", "image/webp");

    private final JobService jobs;
    private final InvoiceService invoices;
    private final ReadModel read;
    private final Lookup lookup;
    private final BookingService booking;

    public StaffJobsController(JobService jobs, InvoiceService invoices, ReadModel read, Lookup lookup, BookingService booking) {
        this.jobs = jobs;
        this.invoices = invoices;
        this.read = read;
        this.lookup = lookup;
        this.booking = booking;
    }

    @GetMapping("/staff/jobs")
    public String list(@RequestParam(defaultValue = "open") String status, @RequestParam(required = false) String q,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date,
            @RequestParam(defaultValue = "false") boolean mine, Model model) {
        StaffPrincipal me = StaffModel.current();
        UUID tech = mine && me.techId() != null ? me.techId() : null;
        List<Map<String, Object>> rows = lookup.jobs(jobs.search("all".equals(status) ? null : status, date, null, null, tech, q));
        if (!"all".equals(status) && !"open".equals(status) && date == null && (q == null || q.isBlank()) && rows.size() > 300)
            rows = rows.subList(rows.size() - 300, rows.size());
        model.addAttribute("nav", "jobs");
        model.addAttribute("rows", rows);
        model.addAttribute("status", status);
        model.addAttribute("q", q == null ? "" : q);
        model.addAttribute("date", date == null ? "" : date.toString());
        model.addAttribute("mine", mine);
        model.addAttribute("statuses", ServiceCatalog.STATUSES);
        return "staff/jobs";
    }

    @GetMapping("/staff/board")
    public String board(Model model) {
        List<Map<String, Object>> open = lookup.jobs(jobs.search("open", null, null, null, null, null));
        Map<String, List<Map<String, Object>>> columns = new LinkedHashMap<>();
        for (String s : ServiceCatalog.STATUSES) {
            if (!"Delivered".equals(s)) columns.put(s, open.stream().filter(j -> s.equals(j.get("status"))).toList());
        }
        model.addAttribute("nav", "board");
        model.addAttribute("columns", columns);
        return "staff/board";
    }

    @GetMapping("/staff/jobs/{id}")
    public String show(@PathVariable UUID id, Model model) {
        Map<String, Object> job = lookup.job(jobs.get(id));
        model.addAttribute("nav", "jobs");
        model.addAttribute("job", job);
        model.addAttribute("statuses", ServiceCatalog.STATUSES);
        model.addAttribute("parts", read.parts());
        model.addAttribute("techs", read.technicians());
        model.addAttribute("labourRate", read.settings() == null ? BigDecimal.ZERO : read.settings().get("labourRate"));
        Object invoiceId = job.get("invoiceId");
        model.addAttribute("invoice", invoiceId == null ? null : invoices.get(Lookup.uuid(invoiceId)));
        return "staff/job";
    }

    @GetMapping("/staff/jobs/new")
    @PreAuthorize(OFFICE)
    public String form(@RequestParam UUID customerId, Model model) {
        Map<String, Object> c = read.customer(customerId);
        if (c == null) throw ApiException.notFound("Customer not found");
        model.addAttribute("nav", "jobs");
        model.addAttribute("customer", c);
        model.addAttribute("vehicles", read.vehiclesOf(customerId));
        model.addAttribute("types", ServiceCatalog.types());
        model.addAttribute("techs", read.technicians());
        model.addAttribute("today", booking.today().toString());
        return "staff/job-new";
    }

    @PostMapping("/staff/jobs")
    @PreAuthorize(OFFICE)
    public String create(@RequestParam UUID customerId, @RequestParam UUID vehicleId, @RequestParam String type,
            @RequestParam(required = false) String techId, @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date,
            @RequestParam(required = false) String start, @RequestParam(required = false) BigDecimal hours,
            @RequestParam(required = false) Integer odoIn, @RequestParam(required = false) String complaint, RedirectAttributes flash) {
        Map<String, Object> out = jobs.create(new Requests.JobCreate(null, customerId, null, vehicleId, null, type,
                blankToNull(techId), date, start == null || start.isBlank() ? null : start, hours, odoIn, complaint),
                StaffModel.current().user());
        @SuppressWarnings("unchecked")
        Map<String, Object> job = (Map<String, Object>) out.get("job");
        flash.addFlashAttribute("ok", "Job card JC-" + job.get("no") + " opened.");
        return "redirect:/staff/jobs/" + job.get("id");
    }

    @PostMapping("/staff/jobs/{id}/status")
    public String status(@PathVariable UUID id, @RequestParam String status, @RequestParam(required = false) String back,
            RedirectAttributes flash) {
        jobs.changeStatus(id, status, StaffModel.current().user());
        flash.addFlashAttribute("ok", "Status changed to " + status + ".");
        return "board".equals(back) ? "redirect:/staff/board" : "redirect:/staff/jobs/" + id;
    }

    @PostMapping("/staff/jobs/{id}/assign")
    @PreAuthorize(OFFICE)
    public String assign(@PathVariable UUID id, @RequestParam(required = false) String techId, RedirectAttributes flash) {
        Map<String, Object> b = new LinkedHashMap<>();
        b.put("techId", blankToNull(techId));
        jobs.update(id, b);
        flash.addFlashAttribute("ok", "Technician updated.");
        return "redirect:/staff/jobs/" + id;
    }

    /** htmx: ticks one checklist item and returns just the checklist. */
    @PostMapping("/staff/jobs/{id}/checklist/{position}")
    public String checklist(@PathVariable UUID id, @PathVariable int position, @RequestParam boolean done, Model model) {
        jobs.toggleChecklist(id, String.valueOf(position), done);
        model.addAttribute("job", jobs.get(id));
        return "staff/job :: checklist";
    }

    @PostMapping("/staff/jobs/{id}/parts")
    public String addPart(@PathVariable UUID id, @RequestParam UUID partId, @RequestParam BigDecimal qty,
            @RequestParam(required = false) BigDecimal price, RedirectAttributes flash) {
        StaffPrincipal me = StaffModel.current();
        jobs.addPart(id, new Requests.PartLine(null, partId, qty, me.isTechnician() ? null : price), me.user());
        flash.addFlashAttribute("ok", "Part added and taken from stock.");
        return "redirect:/staff/jobs/" + id + "#parts";
    }

    @PostMapping("/staff/jobs/{id}/parts/{lineId}/remove")
    public String removePart(@PathVariable UUID id, @PathVariable UUID lineId, RedirectAttributes flash) {
        jobs.removePart(id, lineId, StaffModel.current().user());
        flash.addFlashAttribute("ok", "Part removed and returned to stock.");
        return "redirect:/staff/jobs/" + id + "#parts";
    }

    @PostMapping("/staff/jobs/{id}/labour")
    public String addLabour(@PathVariable UUID id, @RequestParam String desc, @RequestParam BigDecimal hours,
            @RequestParam(required = false) BigDecimal rate, RedirectAttributes flash) {
        StaffPrincipal me = StaffModel.current();
        jobs.addLabour(id, new Requests.LabourLine(null, desc, hours, me.isTechnician() ? null : rate), me.user());
        flash.addFlashAttribute("ok", "Labour added.");
        return "redirect:/staff/jobs/" + id + "#labour";
    }

    @PostMapping("/staff/jobs/{id}/labour/{lineId}/remove")
    public String removeLabour(@PathVariable UUID id, @PathVariable UUID lineId, RedirectAttributes flash) {
        jobs.removeLabour(id, lineId);
        flash.addFlashAttribute("ok", "Labour removed.");
        return "redirect:/staff/jobs/" + id + "#labour";
    }

    @PostMapping("/staff/jobs/{id}/notes")
    public String addNote(@PathVariable UUID id, @RequestParam String text, RedirectAttributes flash) {
        if (text == null || text.isBlank()) throw ApiException.badRequest("Write a note first");
        jobs.addNote(id, null, text, StaffModel.current().user());
        return "redirect:/staff/jobs/" + id + "#notes";
    }

    @PostMapping("/staff/jobs/{id}/photos")
    public String addPhoto(@PathVariable UUID id, @RequestParam("photo") MultipartFile photo, RedirectAttributes flash)
            throws IOException {
        if (photo == null || photo.isEmpty()) throw ApiException.badRequest("Choose a photo first");
        String type = photo.getContentType();
        if (type == null || !IMAGE_TYPES.contains(type)) throw ApiException.badRequest("Photos must be JPEG, PNG or WebP images");
        byte[] bytes = photo.getBytes();
        if (!looksLikeImage(bytes)) throw ApiException.badRequest("That file is not a valid image");
        jobs.addPhoto(id, null, "data:" + type + ";base64," + Base64.getEncoder().encodeToString(bytes));
        flash.addFlashAttribute("ok", "Photo added.");
        return "redirect:/staff/jobs/" + id + "#photos";
    }

    @PostMapping("/staff/jobs/{id}/photos/{photoId}/remove")
    public String removePhoto(@PathVariable UUID id, @PathVariable UUID photoId, RedirectAttributes flash) {
        jobs.removePhoto(id, photoId);
        flash.addFlashAttribute("ok", "Photo removed.");
        return "redirect:/staff/jobs/" + id + "#photos";
    }

    @GetMapping("/staff/photos/{photoId}")
    public ResponseEntity<byte[]> photo(@PathVariable UUID photoId) {
        Map<String, Object> p = jobs.photo(photoId);
        String mime = (String) p.get("mime");
        return ResponseEntity.ok()
                .contentType(MediaType.parseMediaType((IMAGE_TYPES.contains(mime) || "image/gif".equals(mime)) ? mime : "application/octet-stream"))
                .cacheControl(CacheControl.maxAge(java.time.Duration.ofDays(1)).cachePrivate())
                .body((byte[]) p.get("data"));
    }

    @PostMapping("/staff/jobs/{id}/invoice")
    @PreAuthorize(OFFICE)
    public String invoice(@PathVariable UUID id, @RequestParam(required = false) BigDecimal discount, RedirectAttributes flash) {
        Map<String, Object> out = invoices.createForJob(id, null, discount);
        @SuppressWarnings("unchecked")
        Map<String, Object> inv = (Map<String, Object>) out.get("invoice");
        flash.addFlashAttribute("ok", "Invoice INV-" + inv.get("no") + " created.");
        return "redirect:/staff/invoices/" + inv.get("id");
    }

    @PostMapping("/staff/jobs/{id}/delete")
    @PreAuthorize("hasRole('OWNER')")
    public String delete(@PathVariable UUID id, RedirectAttributes flash) {
        jobs.delete(id, StaffModel.current().user());
        flash.addFlashAttribute("ok", "Job card deleted.");
        return "redirect:/staff/jobs";
    }

    /** Checks the file's first bytes really are a JPEG, PNG or WebP image, not something renamed. */
    static boolean looksLikeImage(byte[] b) {
        if (b == null || b.length < 12) return false;
        boolean jpeg = (b[0] & 0xFF) == 0xFF && (b[1] & 0xFF) == 0xD8;
        boolean png = (b[0] & 0xFF) == 0x89 && b[1] == 'P' && b[2] == 'N' && b[3] == 'G';
        boolean webp = b[0] == 'R' && b[1] == 'I' && b[2] == 'F' && b[3] == 'F' && b[8] == 'W' && b[9] == 'E' && b[10] == 'B' && b[11] == 'P';
        return jpeg || png || webp;
    }

    private static UUID blankToNull(String s) {
        return s == null || s.isBlank() ? null : UUID.fromString(s);
    }
}
