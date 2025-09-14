#[starknet::interface]
trait IZKVotingContract<TContractState> {
    fn submit_anonymous_vote(
        ref self: TContractState, 
        vote_option: felt252, 
        nullifier: felt252, 
        eligibility_proof: felt252
    ) -> bool;

    fn is_nullifier_used(
        self: @TContractState, 
        nullifier: felt252
    ) -> bool;

    fn get_vote_count(
        self: @TContractState, 
        option: felt252
    ) -> u256;

    fn verify_eligibility(
        self: @TContractState, 
        proof: felt252, 
        nullifier: felt252
    ) -> bool;

    fn get_total_votes(
        self: @TContractState
    ) -> u256;
}

#[starknet::contract]
mod ZKVotingContract {
    use starknet::{ContractAddress, get_caller_address, get_block_timestamp};
    use core::pedersen::pedersen;

    #[storage]
    struct Storage {
        used_nullifiers: LegacyMap<felt252, bool>,
        vote_counts: LegacyMap<felt252, u256>,
        total_votes: u256,
        voting_deadline: u64,
        eligible_voters_root: felt252,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        AnonymousVoteSubmitted: AnonymousVoteSubmitted,
        VotingStarted: VotingStarted,
        VotingEnded: VotingEnded,
    }

    #[derive(Drop, starknet::Event)]
    struct AnonymousVoteSubmitted {
        #[key]
        nullifier: felt252,
        vote_option: felt252,
        timestamp: u64,
    }

    #[derive(Drop, starknet::Event)]
    struct VotingStarted {
        deadline: u64,
        eligible_voters_root: felt252,
    }

    #[derive(Drop, starknet::Event)]
    struct VotingEnded {
        total_votes: u256,
        timestamp: u64,
    }

    #[constructor]
    fn constructor(
        ref self: ContractState, 
        voting_duration: u64,
        eligible_voters_root: felt252
    ) {
        let deadline = get_block_timestamp() + voting_duration;
        self.voting_deadline.write(deadline);
        self.eligible_voters_root.write(eligible_voters_root);

        self.emit(VotingStarted { 
            deadline, 
            eligible_voters_root 
        });
    }

    #[abi(embed_v0)]
    impl ZKVotingContractImpl of super::IZKVotingContract<ContractState> {
        fn submit_anonymous_vote(
            ref self: ContractState, 
            vote_option: felt252, 
            nullifier: felt252,
            eligibility_proof: felt252
        ) -> bool {
            let current_time = get_block_timestamp();

            // Check if voting is still active
            assert(current_time <= self.voting_deadline.read(), 'Voting has ended');
            
            // Check if nullifier has already been used (prevents double voting)
            assert(!self.used_nullifiers.read(nullifier), 'Nullifier already used');
            
            // Verify eligibility without revealing voter identity
            assert(
                self._verify_anonymous_eligibility(eligibility_proof, nullifier), 
                'Invalid eligibility proof'
            );

            // Mark nullifier as used (prevents double voting)
            self.used_nullifiers.write(nullifier, true);
            
            // Update vote count (public tally)
            let current_count = self.vote_counts.read(vote_option);
            self.vote_counts.write(vote_option, current_count + 1);
            
            // Update total votes
            let total = self.total_votes.read();
            self.total_votes.write(total + 1);

            // Emit event (nullifier is public, but unlinkable to identity)
            self.emit(AnonymousVoteSubmitted {
                nullifier,
                vote_option,
                timestamp: current_time,
            });

            true
        }

        fn is_nullifier_used(self: @ContractState, nullifier: felt252) -> bool {
            self.used_nullifiers.read(nullifier)
        }

        fn get_vote_count(self: @ContractState, option: felt252) -> u256 {
            self.vote_counts.read(option)
        }

        fn verify_eligibility(
            self: @ContractState, 
            proof: felt252, 
            nullifier: felt252
        ) -> bool {
            self._verify_anonymous_eligibility(proof, nullifier)
        }

        fn get_total_votes(self: @ContractState) -> u256 {
            self.total_votes.read()
        }
    }

    #[generate_trait]
    impl InternalFunctions of InternalFunctionsTrait {
        fn _verify_anonymous_eligibility(
            self: @ContractState,
            eligibility_proof: felt252,
            nullifier: felt252
        ) -> bool {
            // In production, this would verify a Merkle proof that the nullifier
            // corresponds to an eligible voter without revealing their identity
            
            // For demo purposes, we use a simplified verification:
            if eligibility_proof == 0 || nullifier == 0 {
                return false;
            }
            
            // Simulate Merkle proof verification
            let verification_hash = pedersen(eligibility_proof, nullifier);
            let root_check = pedersen(verification_hash, self.eligible_voters_root.read());
            
            // In a real implementation, this would check against a Merkle tree
            // For demo: ensure the hash is within expected range (using integer comparison)
            let min_threshold: felt252 = 1000;
            root_check != 0 && verification_hash != 0 && verification_hash != min_threshold
        }

        fn _generate_nullifier(
            self: @ContractState,
            voter_secret: felt252,
            session_id: felt252
        ) -> felt252 {
            // Generate nullifier: Hash(voter_secret, session_id)
            // This is unlinkable to the voter's identity but unique per voter per election
            pedersen(voter_secret, session_id)
        }

        fn _verify_merkle_proof(
            self: @ContractState,
            leaf: felt252,
            proof: Span<felt252>,
            root: felt252
        ) -> bool {
            let mut current_hash = leaf;
            let mut i = 0;
            
            loop {
                if i >= proof.len() {
                    break;
                }
                
                let proof_element = *proof.at(i);
                // In production, would need to handle left/right positioning
                current_hash = pedersen(current_hash, proof_element);
                i += 1;
            };
            
            current_hash == root
        }

        fn _end_voting(ref self: ContractState) {
            let current_time = get_block_timestamp();
            assert(current_time > self.voting_deadline.read(), 'Voting still active');
            
            self.emit(VotingEnded {
                total_votes: self.total_votes.read(),
                timestamp: current_time,
            });
        }
    }
}