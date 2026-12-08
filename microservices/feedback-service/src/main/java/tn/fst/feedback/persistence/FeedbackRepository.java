package tn.fst.feedback.persistence;
import java.util.List;
import org.springframework.data.jpa.repository.JpaRepository;
import tn.fst.feedback.domain.Feedback;
public interface FeedbackRepository extends JpaRepository<Feedback,Long>{
 List<Feedback> findByEventIdOrderByDateAscIdAsc(int eventId);
 List<Feedback> findByEventIdIn(List<Integer> ids);
}
