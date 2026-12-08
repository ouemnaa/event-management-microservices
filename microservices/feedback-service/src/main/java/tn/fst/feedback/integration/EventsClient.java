package tn.fst.feedback.integration;
import java.time.LocalDate;
import org.springframework.cloud.openfeign.FeignClient;
import org.springframework.web.bind.annotation.*;
@FeignClient(name="events-service")
public interface EventsClient {
 record Event(Integer idEvent,String description,LocalDate dateDebut,LocalDate dateFin){}
 record Eligibility(Event event,Boolean registered){}
 @GetMapping("/api/v1/events/{id}/eligibility/{participant}") Eligibility eligibility(@PathVariable("id") int id,@PathVariable("participant") int participant);
 @GetMapping("/api/v1/events/{id}") Event get(@PathVariable("id") int id);
}
