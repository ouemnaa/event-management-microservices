package tn.fst.logisticsclient.controllers;

import java.net.SocketTimeoutException;
import java.util.Map;
import feign.FeignException;
import io.github.resilience4j.ratelimiter.RequestNotPermitted;
import io.github.resilience4j.circuitbreaker.CallNotPermittedException;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import tn.fst.logisticsclient.services.LogisticsResilientService.InvalidDownstreamResponse;

@RestControllerAdvice
public class ClientErrors {
    @ExceptionHandler(RequestNotPermitted.class)
    public ResponseEntity<?> limited(RequestNotPermitted error) {
        return ResponseEntity.status(429).header("Retry-After", "1")
                .body(Map.of("code", "RATE_LIMITED", "message", "Five calls per second are permitted", "degraded", true));
    }
    @ExceptionHandler(CallNotPermittedException.class)
    public ResponseEntity<?> open(CallNotPermittedException error) {
        return fallback(503, "CIRCUIT_OPEN", "Logistics temporarily unavailable; retry later");
    }
    @ExceptionHandler(InvalidDownstreamResponse.class)
    public ResponseEntity<?> invalid(InvalidDownstreamResponse error) {
        return fallback(502, "INVALID_DOWNSTREAM_RESPONSE", error.getMessage());
    }
    @ExceptionHandler(feign.codec.DecodeException.class)
    public ResponseEntity<?> malformed(feign.codec.DecodeException error) {
        return fallback(502, "INVALID_DOWNSTREAM_RESPONSE", "Logistics returned unreadable data");
    }
    @ExceptionHandler(FeignException.class)
    public ResponseEntity<?> downstream(FeignException error) {
        if (error.status() >= 400 && error.status() < 500) {
            return ResponseEntity.status(error.status()).body(Map.of("code", "DOWNSTREAM_REJECTED",
                    "message", "Logistics rejected the request", "degraded", false));
        }
        for (Throwable cause = error; cause != null; cause = cause.getCause()) {
            if (cause instanceof SocketTimeoutException) {
                return fallback(504, "DOWNSTREAM_TIMEOUT", "Logistics exceeded the configured response timeout");
            }
        }
        return fallback(503, "DOWNSTREAM_UNAVAILABLE", "Logistics unavailable; retry later");
    }
    private ResponseEntity<?> fallback(int status, String code, String message) {
        return ResponseEntity.status(status).body(Map.of("code", code, "message", message, "degraded", true));
    }
}
