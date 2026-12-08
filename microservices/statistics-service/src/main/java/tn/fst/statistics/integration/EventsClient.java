package tn.fst.statistics.integration;
import java.util.List;
import java.time.LocalDate;
import java.math.BigDecimal;
import org.springframework.cloud.openfeign.FeignClient;
import org.springframework.web.bind.annotation.GetMapping;
@FeignClient(name="events-service")
public interface EventsClient {
 record Event(Integer idEvent,String description,LocalDate dateDebut,LocalDate dateFin,BigDecimal cout){}
 record Snapshot(Event event,List<Integer> participantIds,List<Integer> logisticsIds){}
 @GetMapping("/api/v1/events/snapshots") List<Snapshot> snapshots();
}
