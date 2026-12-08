package tn.fst.events.api;
import java.net.URI;
import java.time.LocalDate;
import java.util.*;
import jakarta.validation.Valid;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import tn.fst.events.clients.ParticipantResponse;
import tn.fst.events.services.*;
@RestController
@RequestMapping("/api/v1/events")
public class EventController {
 private final EventService events;private final RegistrationStore store;private final RegistrationService registrations;
 public EventController(EventService events,RegistrationStore store,RegistrationService registrations){this.events=events;this.store=store;this.registrations=registrations;}
 @PostMapping public ResponseEntity<EventResponse> create(@Valid @RequestBody EventWriteRequest r){var e=events.create(r);return ResponseEntity.created(URI.create("/api/v1/events/"+e.idEvent())).body(e);}
 @GetMapping public List<EventResponse> list(@RequestParam(name="startFrom",required=false) @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate from,@RequestParam(name="startTo",required=false) @DateTimeFormat(iso=DateTimeFormat.ISO.DATE) LocalDate to){return events.list(from,to);}
 @GetMapping("/upcoming") public List<EventResponse> upcoming(){return events.upcoming();}
 @GetMapping("/{id}") public EventResponse get(@PathVariable("id") int id){return events.get(id);}
 @PutMapping("/{id}") public EventResponse update(@PathVariable("id") int id,@Valid @RequestBody EventWriteRequest r){return events.update(id,r);}
 @DeleteMapping("/{id}") public ResponseEntity<Void> delete(@PathVariable("id") int id){store.deleteEvent(id);return ResponseEntity.noContent().build();}
 @PostMapping("/{id}/participants/{participantId}") public ResponseEntity<Void> register(@PathVariable("id") int id,@PathVariable("participantId") int participantId){registrations.register(id,participantId);return ResponseEntity.created(URI.create("/api/v1/events/"+id+"/participants/"+participantId)).build();}
 @GetMapping("/{id}/participants") public List<ParticipantResponse> participants(@PathVariable("id") int id,@RequestParam(name="page",defaultValue="0") int page,@RequestParam(name="size",defaultValue="100") int size){return registrations.participants(id,page,size);}
 @GetMapping("/{id}/participants/count") public Map<String,Long> count(@PathVariable("id") int id){return Map.of("count",store.count(id));}
 @DeleteMapping("/{id}/participants/{participantId}") public ResponseEntity<Void> remove(@PathVariable("id") int id,@PathVariable("participantId") int participantId){store.remove(id,participantId);return ResponseEntity.noContent().build();}
}
