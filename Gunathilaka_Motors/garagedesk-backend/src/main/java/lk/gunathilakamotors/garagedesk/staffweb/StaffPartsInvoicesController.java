package lk.gunathilakamotors.garagedesk.staffweb;

import java.math.BigDecimal;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.servlet.mvc.support.RedirectAttributes;

import lk.gunathilakamotors.garagedesk.catalog.ServiceCatalog;
import lk.gunathilakamotors.garagedesk.dto.Requests;
import lk.gunathilakamotors.garagedesk.read.ReadModel;
import lk.gunathilakamotors.garagedesk.service.InvoiceService;
import lk.gunathilakamotors.garagedesk.service.StockService;

/** Parts and stock; invoices and payments. */
@Controller
public class StaffPartsInvoicesController {

    private static final String OFFICE = "hasAnyRole('OWNER','ADVISOR')";

    private final StockService stock;
    private final InvoiceService invoices;
    private final ReadModel read;
    private final Lookup lookup;

    public StaffPartsInvoicesController(StockService stock, InvoiceService invoices, ReadModel read, Lookup lookup) {
        this.stock = stock;
        this.invoices = invoices;
        this.read = read;
        this.lookup = lookup;
    }

    /* ---------- parts ---------- */

    @GetMapping("/staff/parts")
    public String parts(@RequestParam(defaultValue = "false") boolean low, @RequestParam(required = false) String q, Model model) {
        List<Map<String, Object>> rows = low ? stock.lowStock() : read.parts();
        String term = q == null ? "" : q.trim().toLowerCase();
        if (!term.isEmpty()) {
            rows = rows.stream().filter(p -> (p.get("name") + " " + p.get("sku") + " " + p.get("cat")).toLowerCase().contains(term)).toList();
        }
        model.addAttribute("nav", "parts");
        model.addAttribute("rows", rows);
        model.addAttribute("low", low);
        model.addAttribute("q", q == null ? "" : q);
        return "staff/parts";
    }

    @GetMapping("/staff/parts/{id}")
    public String part(@PathVariable UUID id, Model model) {
        Map<String, Object> p = read.part(id);
        if (p == null) throw lk.gunathilakamotors.garagedesk.common.ApiException.notFound("Part not found");
        model.addAttribute("nav", "parts");
        model.addAttribute("p", p);
        model.addAttribute("movements", stock.movements(id));
        return "staff/part";
    }

    @PostMapping("/staff/parts")
    @PreAuthorize(OFFICE)
    public String createPart(@RequestParam String sku, @RequestParam String name, @RequestParam(required = false) String cat,
            @RequestParam(required = false) String unit, @RequestParam BigDecimal price, @RequestParam(required = false) BigDecimal cost,
            @RequestParam(required = false) BigDecimal stockQty, @RequestParam(required = false) BigDecimal reorder,
            RedirectAttributes flash) {
        Map<String, Object> p = stock.create(new Requests.Part(null, sku, name, cat, unit, price, cost, stockQty, reorder),
                StaffModel.current().user());
        flash.addFlashAttribute("ok", "Part added.");
        Object id = p.get("id") != null ? p.get("id") : ((Map<?, ?>) p.get("part")).get("id");
        return "redirect:/staff/parts/" + id;
    }

    @PostMapping("/staff/parts/{id}/adjust")
    @PreAuthorize(OFFICE)
    public String adjust(@PathVariable UUID id, @RequestParam BigDecimal change, @RequestParam(required = false) String reason,
            RedirectAttributes flash) {
        stock.adjust(id, new Requests.StockAdjust(change, reason), StaffModel.current().user());
        flash.addFlashAttribute("ok", "Stock updated.");
        return "redirect:/staff/parts/" + id;
    }

    @PostMapping("/staff/parts/{id}")
    @PreAuthorize(OFFICE)
    public String updatePart(@PathVariable UUID id, @RequestParam String name, @RequestParam(required = false) String cat,
            @RequestParam BigDecimal price, @RequestParam(required = false) BigDecimal cost,
            @RequestParam(required = false) BigDecimal reorder, RedirectAttributes flash) {
        stock.update(id, new Requests.Part(null, null, name, cat, null, price, cost, null, reorder));
        flash.addFlashAttribute("ok", "Part updated.");
        return "redirect:/staff/parts/" + id;
    }

    /* ---------- invoices ---------- */

    @GetMapping("/staff/invoices")
    @PreAuthorize(OFFICE)
    public String invoices(@RequestParam(defaultValue = "Unpaid") String status, Model model) {
        List<Map<String, Object>> rows = lookup.invoices(invoices.list("all".equals(status) ? null : status));
        if (rows.size() > 300) rows = rows.subList(0, 300);
        model.addAttribute("nav", "invoices");
        model.addAttribute("rows", rows);
        model.addAttribute("status", status);
        model.addAttribute("statusTabs", List.of("Unpaid", "Paid", "Void", "all"));
        return "staff/invoices";
    }

    @GetMapping("/staff/invoices/{id}")
    @PreAuthorize(OFFICE)
    public String invoice(@PathVariable UUID id, Model model) {
        Map<String, Object> inv = lookup.invoices(List.of(invoices.get(id))).get(0);
        model.addAttribute("nav", "invoices");
        model.addAttribute("inv", inv);
        model.addAttribute("garage", read.settings());
        model.addAttribute("methods", ServiceCatalog.PAYMENT_METHODS);
        return "staff/invoice";
    }

    @PostMapping("/staff/invoices/{id}/pay")
    @PreAuthorize(OFFICE)
    public String pay(@PathVariable UUID id, @RequestParam String method, RedirectAttributes flash) {
        invoices.pay(id, method);
        flash.addFlashAttribute("ok", "Payment recorded.");
        return "redirect:/staff/invoices/" + id;
    }

    @PostMapping("/staff/invoices/{id}/void")
    @PreAuthorize("hasRole('OWNER')")
    public String voidInvoice(@PathVariable UUID id, RedirectAttributes flash) {
        invoices.voidInvoice(id, StaffModel.current().user());
        flash.addFlashAttribute("ok", "Invoice voided. The job's parts and labour can be changed again.");
        return "redirect:/staff/invoices/" + id;
    }
}
