package top.productivitytools.habits.api.services;

import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import top.productivitytools.habits.api.entities.Habit;
import top.productivitytools.habits.api.repositories.HabitRepo;

@Service
@RequiredArgsConstructor
@Slf4j
public class HabitService {
    private final HabitRepo habitRepo;

    public Habit getHabitById(int id) {
        Optional<Habit> habit = habitRepo.findById(id);
        if (habit.isPresent()) {
            return habit.get();
        }
        return null;
    }

    public List<Habit> getHabits() {
        return habitRepo.findAllByOrderBySortOrderAscIdAsc();
    }

    /**
     * Persists a new ordering of habits. {@code ids} lists habit ids in the desired
     * top-to-bottom order. Habits not present in the list keep their relative order
     * and are placed after the listed ones.
     */
    @Transactional
    public boolean reorderHabits(List<Integer> ids) {
        try {
            List<Habit> habits = habitRepo.findAllByOrderBySortOrderAscIdAsc();
            Map<Integer, Habit> byId = new HashMap<>();
            habits.forEach(h -> byId.put(h.getId(), h));

            int position = 1;
            Set<Integer> seen = new HashSet<>();
            for (Integer id : ids) {
                Habit habit = byId.get(id);
                if (habit != null && seen.add(id)) {
                    habit.setSortOrder(position++);
                }
            }
            for (Habit habit : habits) {
                if (!seen.contains(habit.getId())) {
                    habit.setSortOrder(position++);
                }
            }
            habitRepo.saveAll(habits);
            return true;
        } catch (Exception e) {
            log.error("Error reordering habits: {}", e.getMessage(), e);
            return false;
        }
    }

    private Habit newHabitAtEnd(Habit habit) {
        Habit newHabit = new Habit(habit.getName(), habit.getShortName());
        newHabit.setSortOrder(habitRepo.findMaxSortOrder() + 1);
        return newHabit;
    }

    @Transactional
    public boolean addHabit(Habit habit) {
        try {
            // If id is null or 0, treat as new entity
            if (habit.getId() == null || habit.getId() == 0) {
                // Create a new habit without an id to ensure JPA treats it as new
                this.habitRepo.save(newHabitAtEnd(habit));
            } else {
                // For existing habits, check if it exists first
                Optional<Habit> existingHabit = habitRepo.findById(habit.getId());
                if (existingHabit.isPresent()) {
                    // Update existing habit
                    Habit existing = existingHabit.get();
                    existing.setName(habit.getName());
                    existing.setShortName(habit.getShortName());
                    this.habitRepo.save(existing);
                } else {
                    // ID provided but doesn't exist - treat as new by creating without id
                    this.habitRepo.save(newHabitAtEnd(habit));
                }
            }
            return true;
        } catch (Exception e) {
            log.error("Error adding habit: {}", e.getMessage(), e);
            return false;
        }
    }

    public boolean deleteHabit(int id) {
        try {
            this.habitRepo.deleteById(id);
            return true;
        } catch (Exception e) {
            return false;
        }
    }
}
