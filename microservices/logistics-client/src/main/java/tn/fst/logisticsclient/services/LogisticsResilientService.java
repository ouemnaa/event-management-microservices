package tn.fst.logisticsclient.services;

import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import tn.fst.logisticsclient.clients.LogisticsFeignClient;
import tn.fst.logisticsclient.dto.LogisticsDTO;

@Service
@RequiredArgsConstructor
public class LogisticsResilientService {
    private final LogisticsFeignClient client;
    private final ResilientCalls calls;
    public LogisticsDTO getById(Integer id) {
        return calls.execute(() -> {
            LogisticsDTO result = validate(client.getById(id));
            if (!id.equals(result.getIdLog())) throw new InvalidDownstreamResponse();
            return result;
        });
    }
    public String instance() { return calls.execute(client::instance); }
    public static LogisticsDTO validate(LogisticsDTO value) {
        if (value == null || value.getIdLog() == null || value.getDescription() == null
                || value.getReserve() == null || value.getPrixUnit() == null
                || !Float.isFinite(value.getPrixUnit()) || value.getPrixUnit() < 0
                || value.getQuantite() == null || value.getQuantite() < 0) {
            throw new InvalidDownstreamResponse();
        }
        return value;
    }
    public static class InvalidDownstreamResponse extends RuntimeException {
        public InvalidDownstreamResponse() { super("Logistics returned an invalid response"); }
    }
}
