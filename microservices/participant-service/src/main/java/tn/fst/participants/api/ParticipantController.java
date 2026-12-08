package tn.fst.participants.api;
import java.net.URI;
import java.util.List;
import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import tn.fst.participants.services.ParticipantService;
@RestController
@RequestMapping("/api/v1/participants")
public class ParticipantController {
 private final ParticipantService service;
 public ParticipantController(ParticipantService service){this.service=service;}
 @PostMapping public ResponseEntity<ParticipantResponse> create(@Valid @RequestBody ParticipantWriteRequest r){var p=service.create(r);return ResponseEntity.created(URI.create("/api/v1/participants/"+p.idPart())).body(p);}
 @GetMapping public List<ParticipantResponse> list(@RequestParam(name="includeArchived",defaultValue="false") boolean all){return service.list(all);}
 @GetMapping("/batch") public List<ParticipantResponse> batch(@RequestParam("ids") List<Integer> ids){return service.batch(ids);}
 @GetMapping("/{id}") public ParticipantResponse get(@PathVariable("id") int id){return service.get(id);}
 @PutMapping("/{id}") public ParticipantResponse update(@PathVariable("id") int id,@Valid @RequestBody ParticipantWriteRequest r){return service.update(id,r);}
 @DeleteMapping("/{id}") public ResponseEntity<Void> archive(@PathVariable("id") int id){service.archive(id);return ResponseEntity.noContent().build();}
}
