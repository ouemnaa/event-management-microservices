package tn.fst.events.api;
import java.net.SocketTimeoutException;
import jakarta.servlet.http.HttpServletRequest;
import java.util.Map;
import feign.FeignException;
import feign.codec.DecodeException;
import io.github.resilience4j.ratelimiter.RequestNotPermitted;
import io.github.resilience4j.circuitbreaker.CallNotPermittedException;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
@RestControllerAdvice
public class ParticipantErrors {
 private String prefix(HttpServletRequest request){return request.getRequestURI().contains("/logistics")?"LOGISTICS":"PARTICIPANT";}
 private ResponseEntity<?> error(int status,String code){return ResponseEntity.status(status).body(Map.of("status",status,"code",code,"message","Downstream dependency could not complete this request","degraded",true));}
 @ExceptionHandler(RequestNotPermitted.class) public ResponseEntity<?> limited(RequestNotPermitted e){return ResponseEntity.status(429).header("Retry-After","1").body(Map.of("code","RATE_LIMITED","message","Downstream lookup quota exceeded"));}
 @ExceptionHandler(CallNotPermittedException.class) public ResponseEntity<?> open(CallNotPermittedException e,HttpServletRequest request){return error(503,prefix(request)+"_CIRCUIT_OPEN");}
 @ExceptionHandler(DecodeException.class) public ResponseEntity<?> decode(DecodeException e,HttpServletRequest request){return error(502,"INVALID_"+prefix(request)+"_RESPONSE");}
 @ExceptionHandler(FeignException.class) public ResponseEntity<?> feign(FeignException e,HttpServletRequest request){
  String dependency=prefix(request);
  if(e.status()==404)return error(404,dependency+"_NOT_FOUND");
  if(e.status()>=400&&e.status()<500)return error(e.status(),dependency+"_REJECTED");
  for(Throwable c=e;c!=null;c=c.getCause())if(c instanceof SocketTimeoutException)return error(504,dependency+"_TIMEOUT");
  return error(503,dependency+"_UNAVAILABLE");
 }
}
