package tn.fst.events.api;
import java.util.Map;
import org.springframework.context.annotation.Profile;
import org.springframework.web.bind.annotation.*;
import tn.fst.events.services.ResilientCalls;
@Profile("demo") @RestController
public class DemoStateController {
 private final ResilientCalls calls;
 public DemoStateController(ResilientCalls calls){this.calls=calls;}
 @GetMapping("/demo/participants/state") public Map<String,Object> state(){return Map.of("state",calls.breaker().getState().name(),"attempts",calls.attempts(),"transitions",calls.transitions());}
}
