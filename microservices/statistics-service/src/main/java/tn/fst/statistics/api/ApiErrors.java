package tn.fst.statistics.api;
import java.util.Map;
import java.util.stream.Collectors;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.server.ResponseStatusException;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.web.method.annotation.MethodArgumentTypeMismatchException;
@RestControllerAdvice
public class ApiErrors {
 @ExceptionHandler(ResponseStatusException.class)
 public ResponseEntity<?> status(ResponseStatusException e) {return error(e.getStatusCode().value(),"REQUEST_REJECTED",e.getReason());}
 @ExceptionHandler(MethodArgumentNotValidException.class)
 public ResponseEntity<?> validation(MethodArgumentNotValidException e) {return error(400,"INVALID_REQUEST",e.getBindingResult().getFieldErrors().stream().map(f->f.getField()+": "+f.getDefaultMessage()).sorted().collect(Collectors.joining("; ")));}
 @ExceptionHandler({HttpMessageNotReadableException.class,MethodArgumentTypeMismatchException.class})
 public ResponseEntity<?> malformed(Exception e) {return error(400,"INVALID_REQUEST","Malformed JSON, enum, identifier or date");}
 protected ResponseEntity<?> error(int status,String code,String message) {return ResponseEntity.status(status).body(Map.of("status",status,"code",code,"message",message==null?"Request rejected":message));}
}
