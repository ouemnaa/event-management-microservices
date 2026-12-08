package tn.fst.events.api;
import java.util.*;
import org.springframework.web.bind.annotation.*;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;
import tn.fst.events.persistence.*;
@RestController @Transactional(readOnly=true)
public class EventViews {
 private final EventRepository events;private final RegistrationRepository registrations;private final LogisticsLinkRepository logistics;
 public EventViews(EventRepository events,RegistrationRepository registrations,LogisticsLinkRepository logistics){this.events=events;this.registrations=registrations;this.logistics=logistics;}
 public record Eligibility(EventResponse event,boolean registered){}
 public record Snapshot(EventResponse event,List<Integer> participantIds,List<Integer> logisticsIds){}
 @GetMapping("/api/v1/events/{id}/eligibility/{participantId}")
 public Eligibility eligibility(@PathVariable("id") int id,@PathVariable("participantId") int participantId){return new Eligibility(EventResponse.from(events.findById(id).orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND,"Event not found"))),registrations.existsByEventIdAndParticipantId(id,participantId));}
 @GetMapping("/api/v1/events/snapshots")
 public List<Snapshot> snapshots(){var links=logistics.findAll();var regs=registrations.findAll();return events.findAllByOrderByDateDebutAscIdEventAsc().stream().map(e->new Snapshot(EventResponse.from(e),regs.stream().filter(x->x.eventId.equals(e.idEvent)).map(x->x.participantId).toList(),links.stream().filter(x->x.eventId.equals(e.idEvent)).map(x->x.logisticsId).toList())).toList();}
}
