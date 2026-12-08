package tn.fst.statistics.api;
import java.util.List;
import java.time.LocalDate;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.web.bind.annotation.*;
import tn.fst.statistics.services.StatisticsService;
@RestController @RequestMapping("/api/v1/event-stats")
public class StatisticsController {
 private final StatisticsService service;
 public StatisticsController(StatisticsService service){this.service=service;}
 @GetMapping public List<StatisticsService.EventStats> list(){return service.list(null,null,false);}
 @GetMapping("/{id}") public StatisticsService.EventStats detail(@PathVariable("id") int id){return service.detail(id);}
 @GetMapping("/upcoming") public List<StatisticsService.EventStats> upcoming(){return service.list(null,null,true);}
 @GetMapping("/between/{from}/{to}") public List<StatisticsService.EventStats> between(@PathVariable("from") @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate from,@PathVariable("to") @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate to){return service.list(from,to,false);}
 @GetMapping("/summary") public StatisticsService.GlobalStats summary(){return service.summary();}
}
