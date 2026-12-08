package tn.fst.events.api;
import java.util.*;
import java.time.LocalDate;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import tn.fst.events.services.*;
import tn.fst.events.clients.LogisticsFeignClient.Resource;
@RestController @RequestMapping("/api/v1/events")
public class EventLogisticsController {
 private final LogisticsAssociations service;private final LogisticsStore store;
 public EventLogisticsController(LogisticsAssociations service,LogisticsStore store){this.service=service;this.store=store;}
 @PostMapping("/{id}/logistics/{resource}") public ResponseEntity<Void> add(@PathVariable("id") int id,@PathVariable("resource") int resource){service.add(id,resource);return ResponseEntity.status(201).build();}
 @DeleteMapping("/{id}/logistics/{resource}") public ResponseEntity<Void> remove(@PathVariable("id") int id,@PathVariable("resource") int resource){store.remove(id,resource);return ResponseEntity.noContent().build();}
 @GetMapping("/{id}/logistics") public List<Resource> list(@PathVariable("id") int id){return service.list(id);}
 @GetMapping("/{id}/logistics/reserved") public List<Resource> reserved(@PathVariable("id") int id){return service.reserved(id);}
 @GetMapping("/{id}/logistics/cost") public Map<String,java.math.BigDecimal> cost(@PathVariable("id") int id){return Map.of("coutLogistiqueReservee",service.cost(id));}
 @GetMapping("/logistics/reserved") public List<Resource> between(@RequestParam("startFrom") @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate from,@RequestParam("startTo") @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate to){return service.between(from,to);}
}
