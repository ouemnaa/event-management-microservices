package tn.fst.events.api;
import java.net.SocketTimeoutException;
import java.util.Map;
import feign.FeignException;
import feign.codec.DecodeException;
import io.github.resilience4j.ratelimiter.RequestNotPermitted;
import io.github.resilience4j.circuitbreaker.CallNotPermittedException;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
@RestControllerAdvice
public class ParticipantErrors {
 private ResponseEntity<?> error(int status,String code){return ResponseEntity.status(status).body(Map.of("status",status,"code",code,"message","Participant dependency could not complete this request","degraded",true));}
 @ExceptionHandler(RequestNotPermitted.class) public ResponseEntity<?> limited(RequestNotPermitted e){return ResponseEntity.status(429).header("Retry-After","1").body(Map.of("code","RATE_LIMITED","message","Participant lookup quota exceeded"));}
 @ExceptionHandler(CallNotPermittedException.class) public ResponseEntity<?> open(CallNotPermittedException e){return error(503,"PARTICIPANT_CIRCUIT_OPEN");}
 @ExceptionHandler(DecodeException.class) public ResponseEntity<?> decode(DecodeException e){return error(502,"INVALID_PARTICIPANT_RESPONSE");}
 @ExceptionHandler(FeignException.class) public ResponseEntity<?> feign(FeignException e){
  if(e.status()==404)return error(404,"PARTICIPANT_NOT_FOUND");
  if(e.status()>=400&&e.status()<500)return error(e.status(),"PARTICIPANT_REJECTED");
  for(Throwable c=e;c!=null;c=c.getCause())if(c instanceof SocketTimeoutException)return error(504,"PARTICIPANT_TIMEOUT");
  return error(503,"PARTICIPANT_UNAVAILABLE");
 }
}
