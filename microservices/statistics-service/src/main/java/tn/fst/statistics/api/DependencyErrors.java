package tn.fst.statistics.api;
import java.util.Map;
import feign.FeignException;
import feign.codec.DecodeException;
import io.github.resilience4j.ratelimiter.RequestNotPermitted;
import io.github.resilience4j.circuitbreaker.CallNotPermittedException;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
@RestControllerAdvice
public class DependencyErrors {
 private ResponseEntity<?> fail(int status,String code){return ResponseEntity.status(status).body(Map.of("status",status,"code",code,"message","Dependency unavailable or rejected request; no incomplete result was accepted","degraded",true));}
 @ExceptionHandler(RequestNotPermitted.class) public ResponseEntity<?> limited(RequestNotPermitted e){return ResponseEntity.status(429).header("Retry-After","1").body(Map.of("code","DEPENDENCY_RATE_LIMITED"));}
 @ExceptionHandler(CallNotPermittedException.class) public ResponseEntity<?> open(CallNotPermittedException e){return fail(503,"DEPENDENCY_CIRCUIT_OPEN");}
 @ExceptionHandler(DecodeException.class) public ResponseEntity<?> decode(DecodeException e){return fail(502,"INVALID_DEPENDENCY_RESPONSE");}
 @ExceptionHandler(FeignException.class) public ResponseEntity<?> downstream(FeignException e){return fail(e.status()>=400&&e.status()<500?e.status():503,e.status()==404?"DEPENDENCY_NOT_FOUND":"DEPENDENCY_UNAVAILABLE");}
}
