package tn.fst.logistics.services;

import lombok.AccessLevel;
import lombok.RequiredArgsConstructor;
import lombok.experimental.FieldDefaults;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;
import tn.fst.logistics.entities.Logistics;
import tn.fst.logistics.repositories.LogisticsRepository;

import java.util.List;

@Slf4j
@Service
@RequiredArgsConstructor
@FieldDefaults(level = AccessLevel.PRIVATE, makeFinal = true)
public class LogisticsServiceImpl implements ILogisticsService {

    LogisticsRepository logisticsRepository;

    @Override
    public Logistics addLogistics(Logistics logistics) {
        validate(logistics);
        logistics.setArchived(false);
        return logisticsRepository.save(logistics);
    }

    @Override
    public Logistics updateLogistics(Logistics logistics) {
        if (logistics.getIdLog() == null) throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "An id is required for update");
        getLogisticsById(logistics.getIdLog());
        validate(logistics);
        logistics.setArchived(false);
        return logisticsRepository.save(logistics);
    }

    @Override
    public void deleteLogistics(int idLog) {
        getLogisticsById(idLog);
        Logistics value=logisticsRepository.findById(idLog).orElseThrow();
        value.setArchived(true);value.setReserve(false);logisticsRepository.save(value);
    }

    @Override
    public Logistics getLogisticsById(int idLog) {
        return logisticsRepository.findById(idLog).filter(value -> !value.isArchived())
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Logistics not found: " + idLog));
    }

    @Override
    public List<Logistics> getAllLogistics() {
        return logisticsRepository.findAll().stream().filter(value -> !value.isArchived()).toList();
    }

    @Override
    public List<Logistics> getReservedLogistics() {
        return logisticsRepository.findByReserveTrue().stream().filter(value -> !value.isArchived()).toList();
    }

    @Override
    public float calculerCoutTotal(int idLog) {
        Logistics l = getLogisticsById(idLog);
        float total = l.getPrixUnit() * l.getQuantite();
        log.info("Coût total de {} = {}", l.getDescription(), total);
        return total;
    }
    private void validate(Logistics value) {
        if (value.getDescription() == null || value.getDescription().isBlank()
                || !Float.isFinite(value.getPrixUnit()) || value.getPrixUnit() < 0 || value.getQuantite() < 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Description, non-negative price and quantity are required");
        }
    }
}