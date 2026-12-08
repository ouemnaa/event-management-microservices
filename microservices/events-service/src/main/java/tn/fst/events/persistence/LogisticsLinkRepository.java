package tn.fst.events.persistence;
import java.util.List;
import org.springframework.data.jpa.repository.JpaRepository;
import tn.fst.events.domain.LogisticsLink;
public interface LogisticsLinkRepository extends JpaRepository<LogisticsLink,Long> {
 boolean existsByLogisticsId(int id);
 long countByEventId(int id);
 List<LogisticsLink> findByEventId(int id);
 long deleteByEventIdAndLogisticsId(int eventId,int logisticsId);
}
