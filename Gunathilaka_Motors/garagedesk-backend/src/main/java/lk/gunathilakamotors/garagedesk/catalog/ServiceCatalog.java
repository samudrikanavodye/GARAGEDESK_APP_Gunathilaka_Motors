package lk.gunathilakamotors.garagedesk.catalog;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** Service types offered by the workshop and the checklist each job card starts with. */
public final class ServiceCatalog {

    public static final List<String> STATUSES =
            List.of("Booked", "In Progress", "Waiting Parts", "Quality Check", "Ready", "Delivered");
    public static final List<String> FUELS = List.of("Petrol", "Diesel", "Hybrid", "Electric");
    public static final List<String> PAYMENT_METHODS = List.of("Cash", "Card", "Bank transfer");

    public static final Map<String, List<String>> CHECKLISTS = new LinkedHashMap<>();

    static {
        CHECKLISTS.put("Full Service", List.of("Drain and replace engine oil", "Replace oil filter", "Inspect / replace air filter",
                "Check coolant level and condition", "Check brake pads and discs", "Check tyre pressure and tread",
                "Inspect belts and hoses", "Check lights and horn", "Scan for fault codes", "Road test"));
        CHECKLISTS.put("Oil Change", List.of("Drain and replace engine oil", "Replace oil filter", "Reset service reminder", "Check for leaks"));
        CHECKLISTS.put("Brake Service", List.of("Remove wheels and inspect pads", "Measure disc thickness", "Replace brake pads",
                "Bleed brake fluid", "Road test braking"));
        CHECKLISTS.put("AC Repair", List.of("Check vent temperature", "Leak test", "Recover and recharge refrigerant",
                "Replace cabin filter", "Check compressor clutch"));
        CHECKLISTS.put("Engine Diagnostics", List.of("OBD scan and record codes", "Check sensors and wiring", "Inspect spark plugs",
                "Compression / misfire test", "Clear codes and road test"));
        CHECKLISTS.put("Hybrid Service", List.of("Hybrid system health check (scanner)", "Inspect hybrid battery cooling fan and filter",
                "Inverter coolant check", "Engine oil and filter", "12V battery test"));
        CHECKLISTS.put("Wheel Alignment", List.of("Inspect steering and suspension joints", "Set tyre pressures",
                "Four-wheel alignment", "Print alignment report"));
        CHECKLISTS.put("Body & Paint", List.of("Damage assessment photos", "Panel repair", "Primer and paint",
                "Polish and finish", "Final inspection"));
        CHECKLISTS.put("Vehicle Inspection", List.of("Exterior and body condition", "Tyres and wheels", "Brakes",
                "Suspension and steering", "Engine bay, fluids and leaks", "Battery and charging", "Lights and electrics",
                "Underbody and exhaust", "OBD scan", "Road test", "Inspection report to customer"));
        CHECKLISTS.put("General Repair", List.of("Confirm the customer's complaint", "Diagnose the cause",
                "Quote and customer approval", "Repair", "Road test", "Explain the work to the customer"));
    }

    /** What a customer can ask for in the app. Each maps to the job card type used when the car arrives. */
    public static final List<String> APPOINTMENT_KINDS = List.of("Service", "Inspection", "Repair");

    public static String defaultTypeFor(String kind) {
        return switch (kind) {
            case "Inspection" -> "Vehicle Inspection";
            case "Repair" -> "General Repair";
            default -> "Full Service";
        };
    }

    private ServiceCatalog() {
    }

    public static List<String> types() {
        return List.copyOf(CHECKLISTS.keySet());
    }
}
