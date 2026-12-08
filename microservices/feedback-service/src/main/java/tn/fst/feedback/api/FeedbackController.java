package tn.fst.feedback.api;
import java.util.*;
import java.net.URI;
import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import tn.fst.feedback.services.*;
@RestController @RequestMapping("/api/v1/feedback")
public class FeedbackController {
 private final FeedbackService service;private final FeedbackStore store;
 public FeedbackController(FeedbackService service,FeedbackStore store){this.service=service;this.store=store;}
 @PostMapping public ResponseEntity<FeedbackResponse> submit(@Valid @RequestBody FeedbackRequest request){var value=service.submit(request);return ResponseEntity.created(URI.create("/api/v1/feedback/"+value.id())).body(value);}
 @GetMapping("/event/{id}") public List<FeedbackResponse> list(@PathVariable("id") int id){return service.list(id);}
 @GetMapping("/event/{id}/average") public FeedbackStore.Summary average(@PathVariable("id") int id){return service.summary(id);}
 @GetMapping("/event/{id}/count") public Map<String,Long> count(@PathVariable("id") int id){return Map.of("count",service.summary(id).totalFeedbacks());}
 @GetMapping("/summaries") public List<FeedbackStore.Summary> summaries(@RequestParam("eventIds") List<Integer> ids){return store.summaries(ids);}
 @DeleteMapping("/{id}") public ResponseEntity<Void> delete(@PathVariable("id") long id){store.delete(id);return ResponseEntity.noContent().build();}
}
