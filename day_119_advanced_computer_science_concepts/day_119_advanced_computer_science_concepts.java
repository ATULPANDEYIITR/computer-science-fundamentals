import java.util.*;

/* Day 119: DFA recognition and a deliberately bounded subset-sum search. */
class Day119AdvancedComputerScienceConcepts {
    enum State { Q0, Q1, Q2 }
    static final Map<State, Map<Character, State>> TRANSITIONS = Map.of(
            State.Q0, Map.of('0', State.Q1, '1', State.Q0),
            State.Q1, Map.of('0', State.Q1, '1', State.Q2),
            State.Q2, Map.of('0', State.Q1, '1', State.Q0)
    );

    static boolean dfaAccepts(String input) {
        State state = State.Q0;
        for (char symbol : input.toCharArray()) {
            Map<Character, State> row = TRANSITIONS.get(state);
            if (!row.containsKey(symbol))
                throw new IllegalArgumentException("DFA alphabet contains only 0 and 1");
            state = row.get(symbol);
        }
        return state == State.Q2;
    }

    record SearchResult(List<Integer> witness, long checked) {}
    static SearchResult subsetSum(List<Integer> values, int target) {
        if (values.size() > 20 || target < 0 ||
                values.stream().anyMatch(value -> value == null || value <= 0))
            throw new IllegalArgumentException("Use at most 20 positive values and a non-negative target");
        long limit = 1L << values.size();
        long checked = 0;
        for (long mask = 0; mask < limit; mask++) {
            checked++;
            int sum = 0;
            List<Integer> chosen = new ArrayList<>();
            for (int index = 0; index < values.size(); index++) {
                if ((mask & (1L << index)) != 0) {
                    sum += values.get(index);
                    chosen.add(values.get(index));
                }
            }
            if (sum == target) return new SearchResult(List.copyOf(chosen), checked);
        }
        return new SearchResult(null, checked);
    }

    public static void main(String[] args) {
        for (String sample : List.of("", "0", "1", "01", "101", "010", "1101"))
            System.out.println("'" + sample + "' " +
                    (dfaAccepts(sample) ? "accepted" : "rejected"));
        SearchResult result = subsetSum(List.of(3, 5, 7, 10), 15);
        System.out.println("Subset-sum witness: " + result.witness());
        System.out.println("Candidate subsets examined: " + result.checked());
    }
}
